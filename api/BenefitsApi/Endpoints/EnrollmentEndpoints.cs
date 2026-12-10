using System.Security.Claims;
using BenefitsApi.Data;
using BenefitsApi.Models;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.AspNetCore.Mvc;

namespace BenefitsApi.Endpoints;

public static class EnrollmentEndpoints
{
    public static RouteGroupBuilder MapEnrollmentEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/enrollments").WithTags("Enrollments");
        // In production: group.RequireAuthorization("Caseworker") with Entra ID (Azure AD) JWT bearer auth.

        group.MapPost("/{enrollmentId:long}/decision", DecideAsync)
             .WithName("DecideEnrollment")
             .WithSummary("Approve or deny a pending enrollment.");

        group.MapPost("/close-batch", CloseBatchAsync)
             .WithName("CloseEnrollments")
             .WithSummary("Close several approved enrollments in one call (table-valued parameter).");

        return group;
    }

    private static string CurrentUser(ClaimsPrincipal user) =>
        user.Identity?.IsAuthenticated == true && !string.IsNullOrEmpty(user.Identity.Name)
            ? user.Identity.Name
            : "sample-api-user";

    private static async Task<Results<NoContent, NotFound<ProblemDetails>, Conflict<ProblemDetails>, ValidationProblem>> DecideAsync(
        long enrollmentId,
        DecisionRequest request,
        IBenefitsRepository repository,
        ClaimsPrincipal user,
        CancellationToken ct)
    {
        var errors = RequestValidator.Validate(request);
        if (errors.Count > 0)
        {
            return TypedResults.ValidationProblem(errors);
        }

        try
        {
            await repository.DecideEnrollmentAsync(enrollmentId, request, CurrentUser(user), ct);
            return TypedResults.NoContent();
        }
        catch (BusinessRuleException ex) when (ex.ErrorNumber == 50003)
        {
            return TypedResults.NotFound(new ProblemDetails { Title = "Enrollment not found", Detail = ex.Message, Status = 404 });
        }
        catch (BusinessRuleException ex) when (ex.ErrorNumber == 50004)
        {
            return TypedResults.Conflict(new ProblemDetails { Title = "Enrollment already decided", Detail = ex.Message, Status = 409 });
        }
        catch (BusinessRuleException ex)
        {
            return TypedResults.ValidationProblem(new Dictionary<string, string[]> { ["request"] = [ex.Message] });
        }
    }

    private static async Task<Results<Ok<CloseBatchResponse>, ValidationProblem>> CloseBatchAsync(
        CloseBatchRequest request,
        IBenefitsRepository repository,
        ClaimsPrincipal user,
        CancellationToken ct)
    {
        var errors = RequestValidator.Validate(request);
        if (errors.Count > 0)
        {
            return TypedResults.ValidationProblem(errors);
        }

        var ids = request.EnrollmentIds!;
        var closed = await repository.CloseEnrollmentsAsync(ids, CurrentUser(user), ct);
        return TypedResults.Ok(new CloseBatchResponse(ids.Distinct().Count(), closed));
    }
}
