using System.Data;
using Microsoft.Data.SqlClient;

namespace BenefitsApi.Data;

public interface ISqlConnectionFactory
{
    Task<IDbConnection> OpenAsync(CancellationToken ct);
}

/// <summary>
/// Creates pooled SQL connections. In Azure, swap the connection string for one that uses
/// "Authentication=Active Directory Managed Identity" so no password is stored anywhere.
/// </summary>
public sealed class SqlConnectionFactory(string connectionString) : ISqlConnectionFactory
{
    public async Task<IDbConnection> OpenAsync(CancellationToken ct)
    {
        var connection = new SqlConnection(connectionString);
        await connection.OpenAsync(ct);
        return connection;
    }
}
