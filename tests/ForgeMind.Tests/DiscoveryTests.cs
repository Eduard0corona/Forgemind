using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;
using ForgeMind.Infrastructure;
using Xunit;
using Microsoft.AspNetCore.Hosting;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using ForgeMind.Domain;

namespace ForgeMind.Tests;

public sealed class DiscoveryTests : IDisposable
{
    readonly string file = Path.Combine(Path.GetTempPath(), $"fm-{Guid.NewGuid():N}.db");
    WebApplicationFactory<Program> Host() => new WebApplicationFactory<Program>()
        .WithWebHostBuilder(b => b.UseSetting("Storage","Sqlite")
            .UseSetting("ConnectionStrings:Factory", $"Data Source={file};Pooling=False"));

    static async Task<Guid> Project(HttpClient client)
    {
        var response = await client.PostAsJsonAsync("/api/projects", new { name = "Factory" });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("projectId").GetGuid();
    }

    [Theory]
    [InlineData("", "Idea")]
    [InlineData("  ", "Idea")]
    [InlineData("Test", "")]
    [InlineData("Test", "   ")]
    public async Task AC002_RejectBlankInput(string name, string idea)
    {
        using var host = Host();
        using var client = host.CreateClient();
        var project = await Project(client);
        var response = await client.PostAsJsonAsync($"/api/projects/{project}/ideas", new { name, idea });
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        Assert.Empty(db.Ideas);
        Assert.Empty(db.Revisions);
        Assert.Empty(db.Executions);
    }

    [Fact]
    public async Task AC001_AcceptAndRecoverWithoutWorker()
    {
        Guid revision, execution;
        Uri location;
        using (var host = Host())
        using (var client = host.CreateClient())
        {
            var project = await Project(client);
            var saved = await client.PostAsJsonAsync($"/api/projects/{project}/ideas", new { name = "Discovery", idea = "Convertir ideas en specs" });
            Assert.Equal(HttpStatusCode.Created, saved.StatusCode);
            var ids = await saved.Content.ReadFromJsonAsync<JsonElement>();
            revision = ids.GetProperty("revisionId").GetGuid();
            var idea = ids.GetProperty("ideaId").GetGuid();
            client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
            var accepted = await client.PostAsJsonAsync($"/api/ideas/{idea}/analyses", new { revisionId = revision, provider = "Mock", teamEnabled = true });
            Assert.Equal(HttpStatusCode.Accepted, accepted.StatusCode);
            execution = (await accepted.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("executionId").GetGuid();
            location = accepted.Headers.Location!;
            Assert.Equal($"/api/executions/{execution}", location.ToString());
        }
        Assert.True(File.Exists(file));
        using var restarted = Host();
        using var second = restarted.CreateClient();
        var state = await second.GetFromJsonAsync<JsonElement>(location);
        Assert.Equal(execution, state.GetProperty("executionId").GetGuid());
        Assert.Equal(revision, state.GetProperty("revisionId").GetGuid());
        Assert.Equal("QUEUED", state.GetProperty("status").GetString());
    }

    [Fact]
    public async Task CreatedLocationsResolveToTheSavedResources()
    {
        using var host = Host();
        using var client = host.CreateClient();
        var project = await client.PostAsJsonAsync("/api/projects", new { name = "Factory" });
        var readProject = await client.GetFromJsonAsync<JsonElement>(project.Headers.Location!);
        Assert.Equal("Factory", readProject.GetProperty("name").GetString());
        var idea = await client.PostAsJsonAsync($"{project.Headers.Location}/ideas", new { name = "Demo", idea = "Una idea" });
        var readIdea = await client.GetFromJsonAsync<JsonElement>(idea.Headers.Location!);
        Assert.Equal("Una idea", readIdea.GetProperty("idea").GetString());
    }

    // Both requests must finish the existence check before either can insert.
    sealed class InsertGate : SaveChangesInterceptor
    {
        readonly TaskCompletionSource ready = new(TaskCreationOptions.RunContinuationsAsynchronously);
        int arrivals;

        public override async ValueTask<InterceptionResult<int>> SavingChangesAsync(
            DbContextEventData data, InterceptionResult<int> result, CancellationToken ct = default)
        {
            if (data.Context!.ChangeTracker.Entries<Analysis>().Any(e => e.State == EntityState.Added))
            {
                if (Interlocked.Increment(ref arrivals) == 2) ready.TrySetResult();
                await ready.Task.WaitAsync(TimeSpan.FromSeconds(10), ct);
            }
            return result;
        }
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task ConcurrentRequestsShareOneQueueEntry(bool differentPayload)
    {
        var gate = new InsertGate();
        using var original = Host();
        using var host = original.WithWebHostBuilder(b => b.ConfigureServices(services =>
            services.ConfigureDbContext<FactoryDb>(o => o.AddInterceptors(gate))));
        using var client = host.CreateClient();
        var project = await Project(client);
        var created = await client.PostAsJsonAsync($"/api/projects/{project}/ideas", new { name = "Test", idea = "Demo" });
        var ids = await created.Content.ReadFromJsonAsync<JsonElement>();
        var revisionId = ids.GetProperty("revisionId").GetGuid();
        var url = $"{created.Headers.Location}/analyses";
        client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
        Task<HttpResponseMessage> Send(bool teamEnabled) =>
            client.PostAsJsonAsync(url, new { revisionId, provider = "Mock", teamEnabled });

        var replies = await Task.WhenAll(Send(false), Send(differentPayload));
        Assert.Equal(differentPayload ? 1 : 2, replies.Count(r => r.StatusCode == HttpStatusCode.Accepted));
        Assert.Equal(differentPayload ? 1 : 0, replies.Count(r => r.StatusCode == HttpStatusCode.Conflict));
        using var scope = host.Services.CreateScope();
        var job = Assert.Single(scope.ServiceProvider.GetRequiredService<FactoryDb>().Executions);
        foreach (var reply in replies.Where(r => r.IsSuccessStatusCode))
            Assert.Equal($"/api/executions/{job.Id}", reply.Headers.Location!.ToString());
    }

    public void Dispose() => File.Delete(file);
}

