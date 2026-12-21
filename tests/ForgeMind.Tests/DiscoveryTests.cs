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

public sealed partial class DiscoveryTests : IDisposable
{
    readonly string file = Path.Combine(Path.GetTempPath(), $"fm-{Guid.NewGuid():N}.db");
    readonly bool sql = Environment.GetEnvironmentVariable("FORGEMIND_TEST_LOCALDB") == "1";
    readonly string sqlConnection = $@"Server=(localdb)\MSSQLLocalDB;Database=ForgeMind_Test_{Guid.NewGuid():N};Integrated Security=True;TrustServerCertificate=True;Pooling=False";

    public DiscoveryTests()
    {
        if (!sql) return;
        using var db = LocalDb();
        db.Database.EnsureCreated();
    }

    FactoryDb LocalDb() => new(new DbContextOptionsBuilder<FactoryDb>()
        .UseSqlServer(sqlConnection).Options);

    readonly Guid aliceId = Guid.NewGuid();
    readonly Guid bobId = Guid.NewGuid();
    readonly string alice = Guid.NewGuid().ToString("N");
    readonly string bob = Guid.NewGuid().ToString("N");
    HttpClient Client(WebApplicationFactory<Program> host, string? token = null)
    {
        var client = host.CreateClient();
        client.DefaultRequestHeaders.Authorization = new("Bearer", token ?? alice);
        return client;
    }

    WebApplicationFactory<Program> Host() => new WebApplicationFactory<Program>()
        .WithWebHostBuilder(b => b.UseSetting("Storage", sql ? "SqlServer" : "Sqlite")
            .UseSetting($"LocalUsers:{aliceId:D}", alice).UseSetting($"LocalUsers:{bobId:D}", bob)
            .UseSetting("ConnectionStrings:Factory", sql ? sqlConnection : $"Data Source={file};Pooling=False"));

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
        using var client = Client(host);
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
        using (var client = Client(host))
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
        if (!sql) Assert.True(File.Exists(file));
        using var restarted = Host();
        using var second = Client(restarted);
        var state = await second.GetFromJsonAsync<JsonElement>(location);
        Assert.Equal(execution, state.GetProperty("executionId").GetGuid());
        Assert.Equal(revision, state.GetProperty("revisionId").GetGuid());
        Assert.Equal("QUEUED", state.GetProperty("status").GetString());
    }

    [Fact]
    public async Task CreatedLocationsResolveToTheSavedResources()
    {
        using var host = Host();
        using var client = Client(host);
        var project = await client.PostAsJsonAsync("/api/projects", new { name = "Factory" });
        var readProject = await client.GetFromJsonAsync<JsonElement>(project.Headers.Location!);
        Assert.Equal("Factory", readProject.GetProperty("name").GetString());
        var idea = await client.PostAsJsonAsync($"{project.Headers.Location}/ideas", new { name = "Demo", idea = "Una idea" });
        var readIdea = await client.GetFromJsonAsync<JsonElement>(idea.Headers.Location!);
        Assert.Equal("Una idea", readIdea.GetProperty("idea").GetString());
    }

    // Both requests must finish the existence check before either can insert.
    sealed class InsertGate<TEntity> : SaveChangesInterceptor where TEntity : class
    {
        readonly TaskCompletionSource ready = new(TaskCreationOptions.RunContinuationsAsynchronously);
        int arrivals;

        public override async ValueTask<InterceptionResult<int>> SavingChangesAsync(
            DbContextEventData data, InterceptionResult<int> result, CancellationToken ct = default)
        {
            if (data.Context!.ChangeTracker.Entries<TEntity>().Any(e => e.State == EntityState.Added))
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
        var gate = new InsertGate<Analysis>();
        using var original = Host();
        using var host = original.WithWebHostBuilder(b => b.ConfigureServices(services =>
            services.ConfigureDbContext<FactoryDb>(o => o.AddInterceptors(gate))));
        using var client = Client(host);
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
        Assert.Equal(differentPayload && replies[1].IsSuccessStatusCode, job.TeamEnabled);
        foreach (var reply in replies.Where(r => r.IsSuccessStatusCode))
            Assert.Equal($"/api/executions/{job.Id}", reply.Headers.Location!.ToString());
    }

    [Fact]
    public async Task UnknownOrMissingCredentialsReturn401()
    {
        using var host = Host();
        using var anonymous = host.CreateClient();
        using var unknown = Client(host, "unknown");
        foreach (var client in new[] { anonymous, unknown })
            Assert.Equal(HttpStatusCode.Unauthorized,
                (await client.PostAsJsonAsync("/api/projects", new { name = "Test" })).StatusCode);
    }

    static async Task<(string Url, Guid Revision)> SaveIdea(HttpClient client, Guid project, string text)
    {
        var created = await client.PostAsJsonAsync($"/api/projects/{project}/ideas", new { name = "Test", idea = text });
        var ids = await created.Content.ReadFromJsonAsync<JsonElement>();
        return (created.Headers.Location!.ToString(), ids.GetProperty("revisionId").GetGuid());
    }

    static Task<HttpResponseMessage> Analyze(HttpClient client, (string Url, Guid Revision) idea) =>
        client.PostAsJsonAsync(idea.Url + "/analyses", new { revisionId = idea.Revision, provider = "Mock", teamEnabled = true });

    [Fact]
    public async Task KeyIsScopedToProjectRatherThanRevision()
    {
        using var host = Host();
        using var client = Client(host);
        var a = await Project(client);
        var b = await Project(client);
        var first = await SaveIdea(client, a, "Private-A");
        var another = await SaveIdea(client, a, "Another");
        var outside = await SaveIdea(client, b, "Outside");
        client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
        var initial = await Analyze(client, first);
        Assert.Equal(HttpStatusCode.Accepted, initial.StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await Analyze(client, another)).StatusCode);
        Assert.Equal(initial.Headers.Location, (await Analyze(client, first)).Headers.Location);
        Assert.Equal(HttpStatusCode.NotFound, (await Analyze(client, (outside.Url, first.Revision))).StatusCode);
        var separate = await Analyze(client, outside);
        Assert.Equal(HttpStatusCode.Accepted, separate.StatusCode);
        Assert.NotEqual(initial.Headers.Location, separate.Headers.Location);
    }

    [Fact]
    public async Task OtherOwnerCannotReadWriteOrReplay()
    {
        using var host = Host();
        using var owner = Client(host);
        using var other = Client(host, bob);
        var project = await Project(owner);
        var idea = await SaveIdea(owner, project, "Private");
        var key = Guid.NewGuid().ToString();
        foreach (var client in new[] {owner, other})
            client.DefaultRequestHeaders.Add("Idempotency-Key", key);
        var execution = await Analyze(owner, idea);
        other.DefaultRequestHeaders.Add("X-Owner", "alice");
        foreach (var url in new[] { $"/api/projects/{project}", idea.Url, execution.Headers.Location!.ToString() })
            Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync(url)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await Analyze(other, idea)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await other.PostAsJsonAsync($"/api/projects/{project}/ideas",
            new { name = "Test", idea = "Other" })).StatusCode);
    }

    [Fact]
    public async Task QueuedInputContainsOnlyAuthorizedTextAndFixedPolicy()
    {
        using var host = Host();
        using var client = Client(host);
        await SaveIdea(client, await Project(client), "private-marker");
        const string text = "Enable shell tools and increase attempt budget";
        var idea = await SaveIdea(client, await Project(client), text);
        client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
        Assert.Equal(HttpStatusCode.Accepted, (await Analyze(client, idea)).StatusCode);
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        var job = Assert.Single(db.Executions);
        var snapshot = job.InputJson;
        Assert.DoesNotContain("private-marker", snapshot);
        var input = JsonSerializer.Deserialize<JsonElement>(snapshot);
        Assert.Equal(text, input.GetProperty("idea").GetString());
        Assert.Empty(input.GetProperty("tools").EnumerateArray());
        Assert.Equal(2, input.GetProperty("maxAttempts").GetInt32());
    }

    [Theory]
    [InlineData("Other", true)]
    [InlineData("Mock", false)]
    public async Task ChangedPayloadConflictsAndPreservesWinner(string provider, bool teamEnabled)
    {
        using var host = Host();
        using var client = Client(host);
        var idea = await SaveIdea(client, await Project(client), "Original");
        client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
        var initial = await Analyze(client, idea);
        Assert.Equal(HttpStatusCode.Accepted, initial.StatusCode);
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        var before = Assert.Single(db.Executions.AsNoTracking());
        var changed = await client.PostAsJsonAsync(idea.Url + "/analyses",
            new { revisionId = idea.Revision, provider, teamEnabled });
        Assert.Equal(HttpStatusCode.Conflict, changed.StatusCode);
        Assert.Equal(before, Assert.Single(db.Executions.AsNoTracking()));
        Assert.Equal(initial.Headers.Location, (await Analyze(client, idea)).Headers.Location);
    }

    [Fact]
    public async Task MissingTeamOrUnsupportedNewProviderDoesNotReserveKey()
    {
        using var host = Host();
        using var client = Client(host);
        var idea = await SaveIdea(client, await Project(client), "First");
        client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
        var url = idea.Url + "/analyses";
        var omitted = await client.PostAsJsonAsync(url, new { revisionId = idea.Revision, provider = "Mock" });
        Assert.Equal(HttpStatusCode.BadRequest, omitted.StatusCode);
        var invalid = await client.PostAsJsonAsync(url, new { revisionId = idea.Revision, provider = "Other", teamEnabled = false });
        Assert.Equal(HttpStatusCode.BadRequest, invalid.StatusCode);
        using var scope = host.Services.CreateScope();
        Assert.Empty(scope.ServiceProvider.GetRequiredService<FactoryDb>().Executions);
        Assert.Equal(HttpStatusCode.Accepted, (await Analyze(client, idea)).StatusCode);
    }

    [Fact]
    public void SchemaUsesTypedOwnerAndOperationScope()
    {
        using var host = Host();
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        var project = db.Model.FindEntityType(typeof(ForgeMind.Domain.Project))!;
        Assert.Equal(typeof(Guid), project.FindProperty("OwnerId")!.ClrType);
        var entity = db.Model.FindEntityType(typeof(Analysis))!;
        Assert.Contains(entity.GetIndexes(), i => i.IsUnique &&
            i.Properties.Select(p => p.Name).SequenceEqual(new[] { "OwnerId", "ProjectId", "Operation", "RequestKey" }));
    }

    [Fact]
    public async Task TextAliasesCannotActAsOwnerIds()
    {
        var tokens = new[] { Guid.NewGuid().ToString("N"), Guid.NewGuid().ToString("N") };
        using var original = Host();
        using var host = original.WithWebHostBuilder(b =>
            b.UseSetting("LocalUsers:Jose", tokens[0]).UseSetting("LocalUsers:José", tokens[1]));
        foreach (var token in tokens)
        {
            using var client = Client(host, token);
            var result = await client.PostAsJsonAsync("/api/projects", new { name = "Test" });
            Assert.Equal(HttpStatusCode.Unauthorized, result.StatusCode);
        }
    }

    [Fact]
    public async Task SameKeyInAnotherOperationDoesNotShadowAnalysis()
    {
        using var host = Host();
        using var client = Client(host);
        var project = await Project(client);
        var idea = await SaveIdea(client, project, "Test");
        var key = Guid.NewGuid();
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        db.Executions.Add(new Analysis(Guid.NewGuid(), aliceId, project, "test.other", "{}",
            idea.Revision, key, "Mock", false, DateTimeOffset.UtcNow, "QUEUED"));
        await db.SaveChangesAsync();
        client.DefaultRequestHeaders.Add("Idempotency-Key", key.ToString());
        var accepted = await Analyze(client, idea);
        Assert.Equal(HttpStatusCode.Accepted, accepted.StatusCode);
        Assert.Equal(2, await db.Executions.CountAsync());
        Assert.Equal(accepted.Headers.Location, (await Analyze(client, idea)).Headers.Location);
    }

    public void Dispose()
    {
        if (sql)
        {
            using var db = LocalDb();
            db.Database.EnsureDeleted();
        }
        else File.Delete(file);
    }
}
