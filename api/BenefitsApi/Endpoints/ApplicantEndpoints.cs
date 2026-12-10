using BenefitsApi.Data;
using BenefitsApi.Models;
using Microsoft.AspNetCore.Http.HttpResults;

namespace BenefitsApi.Endpoints;

public static class ApplicantEndpoints
{
    public static RouteGroupBuilder MapApplicantEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/applicants").WithTags("Applicants");

        group.MapGet("/", SearchAsync)
             .WithName("SearchApplicants")
             .WithSummary("Search applicants by last name prefix and/or county, with paging.");

        group.MapGet("/{caseNumber}", GetByCaseNumberAsync)
             .WithName("GetApplicant")
             .WithSummary("Get one applicant and their enrollment history.");

        return group;
    }

    private static async Task<Results<Ok<PagedResult<ApplicantSummary>>, ValidationProblem>> SearchAsync(
        IBenefitsRepository repository,
        CancellationToken ct,
        string? lastName = null,
        int? countyId = null,
        int page = 1,
        int pageSize = 25)
    {
        var errors = RequestValidator.ValidateSearch(lastName, page, pageSize);
        if (errors.Count > 0)
        {
            return TypedResults.ValidationProblem(errors);
        }

        var result = await repository.SearchApplicantsAsync(lastName, countyId, page, pageSize, ct);
        return TypedResults.Ok(result);
    }

    private static async Task<Results<Ok<ApplicantDetail>, NotFound, ValidationProblem>> GetByCaseNumberAsync(
        string caseNumber,
        IBenefitsRepository repository,
        CancellationToken ct)
    {
        if (!RequestValidator.IsValidCaseNumber(caseNumber))
        {
            return TypedResults.ValidationProblem(new Dictionary<string, string[]>
            {
                ["caseNumber"] = ["Case number must be 'IA' followed by 10 digits."]
            });
        }

        var applicant = await repository.GetApplicantAsync(caseNumber, ct);
        return applicant is null ? TypedResults.NotFound() : TypedResults.Ok(applicant);
    }
}
