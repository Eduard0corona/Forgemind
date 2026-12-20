using ForgeMind.Infrastructure;
using Microsoft.AspNetCore.Hosting;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using Microsoft.Extensions.DependencyInjection;
using System.Data.Common;
using Xunit;

namespace ForgeMind.Tests;

public sealed partial class DiscoveryTests
{
    sealed class AdvanceOnWrite(Clock clock, int target) : DbCommandInterceptor
    {
        public int Updates;
        public override ValueTask<InterceptionResult<int>> NonQueryExecutingAsync(DbCommand cmd,
            CommandEventData data, InterceptionResult<int> result, CancellationToken ct = default)
        {
            if (cmd.CommandText.TrimStart().StartsWith("UPDATE", StringComparison.OrdinalIgnoreCase)
                && cmd.CommandText.Contains("Executions", StringComparison.Ordinal)
                && ++Updates == target)
                clock.Now = clock.Now.AddSeconds(61);
            return new(result);
        }
    }

    [Theory]
    [InlineData(1)]
    [InlineData(2)]
    [InlineData(3)]
    [InlineData(4)]
    public async Task Review_LeaseMustStillBeValidAtSqlWrite(int delayAt)
    {
        using var host = Host();
        using var client = Client(host);
        await Enqueue(client);
        var probe = new Probe();
        var clock = new Clock();
        var delay = new AdvanceOnWrite(clock, delayAt);
        using var paused = host.WithWebHostBuilder(b => b.ConfigureServices(s =>
            s.ConfigureDbContext<FactoryDb>(o => o.AddInterceptors(delay))));
        await Step(paused.Services, probe, clock);
        if (delayAt > 2) await Step(paused.Services, probe, clock);
        Assert.True(delay.Updates >= delayAt);
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        var job = Assert.Single(db.Executions);
        Assert.Empty(db.Artifacts);
        if (delayAt == 3) Assert.Null(job.LeaseToken);
        if (delayAt == 1)
        {
            Assert.Equal(0, probe.Calls);
            Assert.Equal("QUEUED", job.Status);
            Assert.Empty(db.Attempts);
        }
        else if (delayAt == 2)
        {
            Assert.Equal("RUNNING", job.Status);
            Assert.Null(Assert.Single(db.Attempts).Response);
        }
        else
        {
            Assert.Equal("VALIDATING", job.Status);
            Assert.NotNull(Assert.Single(db.Attempts).Response);
        }
        for (int i = 0; i < 3 && await Step(host.Services,probe,clock); i++) { }
        Assert.Single(db.Artifacts);
        Assert.Equal(delayAt == 2 ? 2 : 1, probe.Calls);
    }

    [Fact]
    public async Task Review_ValidationWriteFailsThreeTimes()
    {
        using var host = Host();
        using var client = Client(host);
        await Enqueue(client);
        var probe = new Probe();
        var clock = new Clock();
        await Step(host.Services, probe, clock);
        using var failing = host.WithWebHostBuilder(b => b.ConfigureServices(s =>
            s.ConfigureDbContext<FactoryDb>(o => o.AddInterceptors(new RejectArtifact()))));
        for (int n=0;n<3;n++)
        {
            await Assert.ThrowsAsync<IOException>(() => Step(failing.Services,probe,clock));
            clock.Now = clock.Now.AddMinutes(2);
        }
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        var job = Assert.Single(db.Executions);
        Assert.Equal("VALIDATING",job.Status);
        Assert.Null(job.Reason);
        Assert.Equal(1, job.AttemptCount);
        Assert.Equal(1,probe.Calls);
        Assert.Empty(db.Artifacts);
        Assert.True(await Step(host.Services,probe,clock));
        Assert.Single(db.Artifacts);
        Assert.Equal(1,probe.Calls);
    }

    [Fact]
    public async Task Review_TwoWorkersClaimSameJob()
    {
        using var host = Host();
        using var client = Client(host);
        await Enqueue(client);
        var probe = new Probe();
        var clock = new Clock();
        var steps = Enumerable.Range(0,2).Select(i => Task.Run(()=>Step(host.Services,probe,clock))).ToArray();
        await Task.WhenAll(steps);
        await Step(host.Services,probe,clock);
        Assert.Equal(1,probe.Calls);
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        Assert.Single(db.Artifacts);
        Assert.Single(db.Attempts);
    }
}
