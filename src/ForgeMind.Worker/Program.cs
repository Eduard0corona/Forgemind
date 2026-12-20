using ForgeMind.Application;
using ForgeMind.Infrastructure;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

var builder = Host.CreateApplicationBuilder(args);
var connection = builder.Configuration.GetConnectionString("Factory")
    ?? throw new InvalidOperationException("Configure ConnectionStrings__Factory for the same database as the API.");
builder.Services.AddDbContext<FactoryDb>(o =>
{
    switch (builder.Configuration["Storage"] ?? "Sqlite")
    {
        case "Sqlite": o.UseSqlite(connection); break;
        case "SqlServer": o.UseSqlServer(connection); break;
        default: throw new InvalidOperationException("Unknown storage");
    }
});
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddSingleton<ISimulationProvider, MockProvider>();
builder.Services.AddScoped<DiscoveryRunner>();
builder.Services.AddHostedService<Processor>();
await builder.Build().RunAsync();

internal sealed class Processor(IServiceScopeFactory scopes, ILogger<Processor> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                if (await scope.ServiceProvider.GetRequiredService<DiscoveryRunner>().StepAsync(ct)) continue;
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested) { break; }
            catch (Exception error)
            {
                log.LogError("Worker step failed ({Type}). Retrying after backoff.", error.GetType().Name);
                await Task.Delay(TimeSpan.FromSeconds(5), ct);
                continue;
            }
            await Task.Delay(TimeSpan.FromSeconds(1), ct);
        }
    }
}
