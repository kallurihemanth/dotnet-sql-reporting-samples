using BenefitsApi.Data;
using BenefitsApi.Endpoints;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("BenefitsSample")
    ?? throw new InvalidOperationException("Connection string 'BenefitsSample' is missing.");

builder.Services.AddSingleton<ISqlConnectionFactory>(new SqlConnectionFactory(connectionString));
builder.Services.AddScoped<IBenefitsRepository, BenefitsRepository>();

// RFC 7807 problem+json for every error response, including unhandled exceptions
builder.Services.AddProblemDetails();
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();
builder.Services.AddHealthChecks();

var app = builder.Build();

app.UseExceptionHandler();   // unhandled exceptions -> 500 ProblemDetails, no stack trace leaked
app.UseStatusCodePages();

if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}

app.UseHttpsRedirection();

app.MapHealthChecks("/health");
app.MapApplicantEndpoints();
app.MapEnrollmentEndpoints();

app.Run();

// Lets integration tests use WebApplicationFactory<Program>
public partial class Program { }
