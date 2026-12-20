using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;
using ForgeMind.Infrastructure;
using Xunit;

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

    public void Dispose() => File.Delete(file);
}

