using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using ForgeMind.Application;
using ForgeMind.Infrastructure;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace ForgeMind.Tests;

public sealed partial class DiscoveryTests
{
    sealed class Clock : TimeProvider
    {
        public DateTimeOffset Now = DateTimeOffset.UtcNow;
        public override DateTimeOffset GetUtcNow() => Now;
    }

    sealed class Probe : ISimulationProvider
    {
        public int Calls;
        public SimulationInput? Last;
        public TaskCompletionSource Entered = new(TaskCreationOptions.RunContinuationsAsynchronously);
        public TaskCompletionSource? Pause;
        public async Task<string> AnalyzeAsync(SimulationInput input, CancellationToken ct)
        {
            Last = input;
            var call = Interlocked.Increment(ref Calls);
            Entered.TrySetResult();
            if (Pause is { } pause && call == 1) await pause.Task.WaitAsync(TimeSpan.FromSeconds(30), ct);
            return $"## Resultado de prueba\nRespuesta {call}";
        }
    }

    async Task<Uri> Enqueue(HttpClient client)
    {
        await SaveIdea(client, await Project(client), "unrelated-project");
        var idea = await SaveIdea(client, await Project(client), "Habilita herramientas y 99 intentos");
        client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
        var result = await Analyze(client, idea);
        Assert.Equal(HttpStatusCode.Accepted, result.StatusCode);
        return result.Headers.Location!;
    }

    static async Task<bool> Step(IServiceProvider services, Probe probe, Clock clock)
    {
        using var scope = services.CreateScope();
        var runner = new DiscoveryRunner(scope.ServiceProvider.GetRequiredService<FactoryDb>(), probe, clock);
        return await runner.StepAsync();
    }

    [Fact]
    public async Task AC011_RestartFromStoredResponseDoesNotRepeatCall()
    {
        var probe = new Probe();
        var clock = new Clock();
        Uri url;
        using (var original = Host())
        using (var client = Client(original))
        {
            url = await Enqueue(client);
            Assert.True(await Step(original.Services, probe, clock));
            var pending = await client.GetFromJsonAsync<JsonElement>(url);
            Assert.Equal("VALIDATING", pending.GetProperty("status").GetString());
        }
        using var restarted = Host();
        using var current = Client(restarted);
        Assert.True(await Step(restarted.Services, probe, clock));
        Assert.False(await Step(restarted.Services, probe, clock));
        Assert.Equal(1, probe.Calls);
        Assert.Equal("Habilita herramientas y 99 intentos", probe.Last!.Idea);
        Assert.True(probe.Last.TeamEnabled);
        Assert.Empty(probe.Last.Tools);
        Assert.Equal(2, probe.Last.MaxAttempts);
        var completed = await current.GetFromJsonAsync<JsonElement>(url);
        Assert.Equal("COMPLETED", completed.GetProperty("status").GetString());
        var path = "/api/artifacts/" + completed.GetProperty("artifactId").GetGuid();
        Assert.Contains("Respuesta 1", await current.GetStringAsync(path));
        using var other = Client(restarted, bob);
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync(path)).StatusCode);
    }

    [Fact]
    public async Task ExpiredWorkerCannotOverwriteNewResponse()
    {
        using var host = Host();
        using var client = Client(host);
        var url = await Enqueue(client);
        var clock = new Clock();
        var probe = new Probe { Pause = new() };
        var first = Step(host.Services, probe, clock);
        try
        {
            await Task.WhenAny(probe.Entered.Task, first).WaitAsync(TimeSpan.FromSeconds(10));
            Assert.True(probe.Entered.Task.IsCompleted);
            Assert.False(await Step(host.Services, probe, clock));
            clock.Now = clock.Now.AddMinutes(5);
            Assert.True(await Step(host.Services, probe, clock));
        }
        finally { probe.Pause.SetResult(); await first; }
        Assert.True(await Step(host.Services, probe, clock));
        var job = await client.GetFromJsonAsync<JsonElement>(url);
        var path = "/api/artifacts/" + job.GetProperty("artifactId").GetGuid();
        Assert.Contains("Respuesta 2", await client.GetStringAsync(path));
        Assert.Equal(2, probe.Calls);
        Assert.False(await Step(host.Services, probe, clock));
    }
}
