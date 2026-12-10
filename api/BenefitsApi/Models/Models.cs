namespace BenefitsApi.Models;

/// <summary>Row returned by dbo.usp_Applicant_Search.</summary>
public sealed class ApplicantSummary
{
    public int ApplicantId { get; init; }
    public string CaseNumber { get; init; } = "";
    public string FirstName { get; init; } = "";
    public string LastName { get; init; } = "";
    public DateTime DateOfBirth { get; init; }
    public string CountyName { get; init; } = "";
    public int ActiveEnrollments { get; init; }
}

public sealed class EnrollmentItem
{
    public long EnrollmentId { get; init; }
    public string ProgramName { get; init; } = "";
    public string Status { get; init; } = "";
    public DateTime ApplicationDate { get; init; }
    public DateTime? DecisionDate { get; init; }
    public decimal? MonthlyBenefit { get; init; }
}

public sealed class ApplicantDetail
{
    public int ApplicantId { get; init; }
    public string CaseNumber { get; init; } = "";
    public string FirstName { get; init; } = "";
    public string LastName { get; init; } = "";
    public DateTime DateOfBirth { get; init; }
    public string CountyName { get; init; } = "";
    public IReadOnlyList<EnrollmentItem> Enrollments { get; set; } = Array.Empty<EnrollmentItem>();
}

public sealed record PagedResult<T>(IReadOnlyList<T> Items, int Page, int PageSize, int TotalRows)
{
    public int TotalPages => PageSize == 0 ? 0 : (int)Math.Ceiling(TotalRows / (double)PageSize);
}

/// <summary>Request body for deciding a pending enrollment.</summary>
public sealed record DecisionRequest(string? Status, decimal? MonthlyBenefit);

/// <summary>Request body for closing several approved enrollments in one call.</summary>
public sealed record CloseBatchRequest(IReadOnlyList<long>? EnrollmentIds);

public sealed record CloseBatchResponse(int Requested, int Closed);
