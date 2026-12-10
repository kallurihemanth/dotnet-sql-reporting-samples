using System.Text.RegularExpressions;

namespace BenefitsApi.Models;

/// <summary>
/// Request validation kept in plain static methods so it is easy to unit test.
/// Returns the dictionary shape expected by TypedResults.ValidationProblem.
/// The stored procedures validate again - the database is the last line of defense.
/// </summary>
public static partial class RequestValidator
{
    public const int MaxBatchSize = 500;

    [GeneratedRegex(@"^IA\d{10}$")]
    private static partial Regex CaseNumberRegex();

    public static bool IsValidCaseNumber(string? caseNumber) =>
        caseNumber is not null && CaseNumberRegex().IsMatch(caseNumber);

    public static Dictionary<string, string[]> Validate(DecisionRequest request)
    {
        var errors = new Dictionary<string, string[]>();

        if (request.Status is not ("Approved" or "Denied"))
        {
            errors["status"] = ["Status must be 'Approved' or 'Denied'."];
        }

        if (request.Status == "Approved" && (request.MonthlyBenefit is null or <= 0m))
        {
            errors["monthlyBenefit"] = ["An approved enrollment needs a monthly benefit greater than 0."];
        }

        if (request.Status == "Denied" && request.MonthlyBenefit is not null)
        {
            errors["monthlyBenefit"] = ["A denied enrollment cannot have a monthly benefit."];
        }

        if (request.MonthlyBenefit is > 99_999_999.99m)
        {
            errors["monthlyBenefit"] = ["Monthly benefit is too large."];
        }

        return errors;
    }

    public static Dictionary<string, string[]> Validate(CloseBatchRequest request)
    {
        var errors = new Dictionary<string, string[]>();
        var ids = request.EnrollmentIds;

        if (ids is null || ids.Count == 0)
        {
            errors["enrollmentIds"] = ["Provide at least one enrollment id."];
        }
        else if (ids.Count > MaxBatchSize)
        {
            errors["enrollmentIds"] = [$"No more than {MaxBatchSize} ids per request."];
        }
        else if (ids.Any(id => id <= 0))
        {
            errors["enrollmentIds"] = ["Enrollment ids must be positive numbers."];
        }

        return errors;
    }

    public static Dictionary<string, string[]> ValidateSearch(string? lastName, int page, int pageSize)
    {
        var errors = new Dictionary<string, string[]>();

        if (lastName is { Length: > 50 })
        {
            errors["lastName"] = ["Last name search must be 50 characters or fewer."];
        }

        if (page < 1)
        {
            errors["page"] = ["Page must be 1 or greater."];
        }

        if (pageSize is < 1 or > 100)
        {
            errors["pageSize"] = ["Page size must be between 1 and 100."];
        }

        return errors;
    }
}
