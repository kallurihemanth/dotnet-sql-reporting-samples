using BenefitsApi.Models;
using Xunit;

namespace BenefitsApi.Tests;

public class RequestValidatorTests
{
    [Theory]
    [InlineData("IA0000012345", true)]
    [InlineData("IA00000123", false)]      // too short
    [InlineData("ia0000012345", false)]    // lower-case prefix
    [InlineData("IA00000X2345", false)]    // letter in number part
    [InlineData("", false)]
    [InlineData(null, false)]
    public void IsValidCaseNumber_ChecksFormat(string? caseNumber, bool expected)
    {
        Assert.Equal(expected, RequestValidator.IsValidCaseNumber(caseNumber));
    }

    [Fact]
    public void Decision_Approved_WithBenefit_IsValid()
    {
        var errors = RequestValidator.Validate(new DecisionRequest("Approved", 412.00m));
        Assert.Empty(errors);
    }

    [Fact]
    public void Decision_Denied_WithoutBenefit_IsValid()
    {
        var errors = RequestValidator.Validate(new DecisionRequest("Denied", null));
        Assert.Empty(errors);
    }

    [Theory]
    [InlineData(null)]
    [InlineData(0)]
    [InlineData(-5)]
    public void Decision_Approved_WithoutPositiveBenefit_IsInvalid(int? benefit)
    {
        var errors = RequestValidator.Validate(new DecisionRequest("Approved", benefit));
        Assert.True(errors.ContainsKey("monthlyBenefit"));
    }

    [Fact]
    public void Decision_Denied_WithBenefit_IsInvalid()
    {
        var errors = RequestValidator.Validate(new DecisionRequest("Denied", 100m));
        Assert.True(errors.ContainsKey("monthlyBenefit"));
    }

    [Theory]
    [InlineData("Pending")]
    [InlineData("approved")]
    [InlineData(null)]
    public void Decision_UnknownStatus_IsInvalid(string? status)
    {
        var errors = RequestValidator.Validate(new DecisionRequest(status, null));
        Assert.True(errors.ContainsKey("status"));
    }

    [Fact]
    public void CloseBatch_Empty_IsInvalid()
    {
        Assert.True(RequestValidator.Validate(new CloseBatchRequest([])).ContainsKey("enrollmentIds"));
        Assert.True(RequestValidator.Validate(new CloseBatchRequest(null)).ContainsKey("enrollmentIds"));
    }

    [Fact]
    public void CloseBatch_TooMany_IsInvalid()
    {
        var ids = Enumerable.Range(1, RequestValidator.MaxBatchSize + 1).Select(i => (long)i).ToList();
        Assert.True(RequestValidator.Validate(new CloseBatchRequest(ids)).ContainsKey("enrollmentIds"));
    }

    [Fact]
    public void CloseBatch_NonPositiveId_IsInvalid()
    {
        Assert.True(RequestValidator.Validate(new CloseBatchRequest([5, 0])).ContainsKey("enrollmentIds"));
    }

    [Theory]
    [InlineData(0, 25, "page")]
    [InlineData(1, 0, "pageSize")]
    [InlineData(1, 101, "pageSize")]
    public void Search_BadPaging_IsInvalid(int page, int pageSize, string expectedKey)
    {
        Assert.True(RequestValidator.ValidateSearch(null, page, pageSize).ContainsKey(expectedKey));
    }
}
