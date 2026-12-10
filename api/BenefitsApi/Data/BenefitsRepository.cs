using System.Data;
using BenefitsApi.Models;
using Dapper;
using Microsoft.Data.SqlClient;

namespace BenefitsApi.Data;

public interface IBenefitsRepository
{
    Task<PagedResult<ApplicantSummary>> SearchApplicantsAsync(string? lastName, int? countyId, int page, int pageSize, CancellationToken ct);
    Task<ApplicantDetail?> GetApplicantAsync(string caseNumber, CancellationToken ct);
    Task DecideEnrollmentAsync(long enrollmentId, DecisionRequest request, string changedBy, CancellationToken ct);
    Task<int> CloseEnrollmentsAsync(IReadOnlyList<long> enrollmentIds, string changedBy, CancellationToken ct);
}

/// <summary>Thrown for business-rule errors raised by the stored procedures (THROW 5000x).</summary>
public sealed class BusinessRuleException(int errorNumber, string message) : Exception(message)
{
    public int ErrorNumber { get; } = errorNumber;
}

public sealed class BenefitsRepository(ISqlConnectionFactory connectionFactory, ILogger<BenefitsRepository> logger)
    : IBenefitsRepository
{
    private const int CommandTimeoutSeconds = 30;

    private sealed class SearchRow
    {
        public int ApplicantId { get; init; }
        public string CaseNumber { get; init; } = "";
        public string FirstName { get; init; } = "";
        public string LastName { get; init; } = "";
        public DateTime DateOfBirth { get; init; }
        public string CountyName { get; init; } = "";
        public int ActiveEnrollments { get; init; }
        public int TotalRows { get; init; }
    }

    public async Task<PagedResult<ApplicantSummary>> SearchApplicantsAsync(
        string? lastName, int? countyId, int page, int pageSize, CancellationToken ct)
    {
        using var connection = await connectionFactory.OpenAsync(ct);

        var rows = (await connection.QueryAsync<SearchRow>(new CommandDefinition(
            "dbo.usp_Applicant_Search",
            new
            {
                LastName = string.IsNullOrWhiteSpace(lastName) ? null : lastName.Trim(),
                CountyId = countyId,
                PageNumber = page,
                PageSize = pageSize
            },
            commandType: CommandType.StoredProcedure,
            commandTimeout: CommandTimeoutSeconds,
            cancellationToken: ct))).ToList();

        var items = rows.Select(r => new ApplicantSummary
        {
            ApplicantId = r.ApplicantId,
            CaseNumber = r.CaseNumber,
            FirstName = r.FirstName,
            LastName = r.LastName,
            DateOfBirth = r.DateOfBirth,
            CountyName = r.CountyName,
            ActiveEnrollments = r.ActiveEnrollments
        }).ToList();

        return new PagedResult<ApplicantSummary>(items, page, pageSize, rows.FirstOrDefault()?.TotalRows ?? 0);
    }

    public async Task<ApplicantDetail?> GetApplicantAsync(string caseNumber, CancellationToken ct)
    {
        const string sql = """
            SELECT a.ApplicantId, a.CaseNumber, a.FirstName, a.LastName, a.DateOfBirth, c.CountyName
            FROM dbo.Applicant a
            JOIN dbo.County c ON c.CountyId = a.CountyId
            WHERE a.CaseNumber = @CaseNumber;

            SELECT e.EnrollmentId, p.ProgramName, e.Status, e.ApplicationDate, e.DecisionDate, e.MonthlyBenefit
            FROM dbo.Enrollment e
            JOIN dbo.Applicant a ON a.ApplicantId = e.ApplicantId
            JOIN dbo.Program p   ON p.ProgramId   = e.ProgramId
            WHERE a.CaseNumber = @CaseNumber
            ORDER BY e.ApplicationDate DESC;
            """;

        // CaseNumber is VARCHAR(12): send it as ANSI so SQL Server can seek on the index.
        // A default .NET string goes over as NVARCHAR and causes CONVERT_IMPLICIT (see sql/05_performance_tuning.sql).
        var parameters = new { CaseNumber = new DbString { Value = caseNumber, IsAnsi = true, Length = 12 } };

        using var connection = await connectionFactory.OpenAsync(ct);
        using var multi = await connection.QueryMultipleAsync(new CommandDefinition(
            sql, parameters, commandTimeout: CommandTimeoutSeconds, cancellationToken: ct));

        var applicant = await multi.ReadSingleOrDefaultAsync<ApplicantDetail>();
        if (applicant is null)
        {
            return null;
        }

        applicant.Enrollments = (await multi.ReadAsync<EnrollmentItem>()).ToList();
        return applicant;
    }

    public async Task DecideEnrollmentAsync(long enrollmentId, DecisionRequest request, string changedBy, CancellationToken ct)
    {
        using var connection = await connectionFactory.OpenAsync(ct);
        try
        {
            await connection.ExecuteAsync(new CommandDefinition(
                "dbo.usp_Enrollment_Decide",
                new
                {
                    EnrollmentId = enrollmentId,
                    NewStatus = request.Status,
                    request.MonthlyBenefit,
                    ChangedBy = changedBy
                },
                commandType: CommandType.StoredProcedure,
                commandTimeout: CommandTimeoutSeconds,
                cancellationToken: ct));

            logger.LogInformation("Enrollment {EnrollmentId} decided as {Status} by {User}",
                enrollmentId, request.Status, changedBy);
        }
        catch (SqlException ex) when (ex.Number is >= 50001 and <= 50099)
        {
            // Business rule raised by THROW in the procedure - not a server fault
            throw new BusinessRuleException(ex.Number, ex.Message);
        }
    }

    public async Task<int> CloseEnrollmentsAsync(IReadOnlyList<long> enrollmentIds, string changedBy, CancellationToken ct)
    {
        // Table-valued parameter: one round trip instead of one call per id
        var table = new DataTable();
        table.Columns.Add("EnrollmentId", typeof(long));
        foreach (var id in enrollmentIds.Distinct())
        {
            table.Rows.Add(id);
        }

        using var connection = await connectionFactory.OpenAsync(ct);
        return await connection.QuerySingleAsync<int>(new CommandDefinition(
            "dbo.usp_Enrollment_CloseBatch",
            new { Ids = table.AsTableValuedParameter("dbo.EnrollmentIdList"), ChangedBy = changedBy },
            commandType: CommandType.StoredProcedure,
            commandTimeout: CommandTimeoutSeconds,
            cancellationToken: ct));
    }
}
