using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using ForgeMind.Infrastructure;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace ForgeMind.Tests;

public sealed partial class DiscoveryTests
{
    [Fact]
    public void AC024_SqlServerAllowsManyImportsButOnlyOneArtifactPerExecution()
    {
        using var db = LocalDb();
        var sql = db.Database.GenerateCreateScript();
        Assert.Contains("[ExecutionId] uniqueidentifier NULL", sql);
        Assert.Contains("FOREIGN KEY ([RevisionId]) REFERENCES [Revisions] ([Id])", sql);
        Assert.Contains("CREATE UNIQUE INDEX [IX_Artifacts_ExecutionId] ON [Artifacts] ([ExecutionId]) WHERE [ExecutionId] IS NOT NULL", sql);
        Assert.Contains("FOREIGN KEY ([ExecutionId], [RevisionId]) REFERENCES [Executions] ([Id], [RevisionId])", sql);
    }

    [Fact]
    public async Task AC024_ImportsBelongToExplicitRevisionAndNeverClaimExecution()
    {
        using var host = Host();
        using var client = Client(host);
        var project = await Project(client);
        var first = await SaveIdea(client, project, "Inventario");
        var other = await SaveIdea(client, project, "Otra");
        var next = await Refine(client, first.Url, first.Revision, "Inventario actualizado");
        Assert.Equal(HttpStatusCode.Created, next.StatusCode);
        const string body = "## Próximos pasos\n\n- [[Catálogos]]\n\n<script>test()</script>";
        var input = new { revisionId = first.Revision, markdown = body, declaredProvider = "Claude Code" };
        using var stranger = Client(host, bob);
        var url = first.Url + "/imports";
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PostAsJsonAsync(url, input)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await client.PostAsJsonAsync(other.Url + "/imports", input)).StatusCode);
        var response = await client.PostAsJsonAsync(url, input);
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var location = response.Headers.Location!;
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync(location)).StatusCode);
        var download = await client.GetAsync(location);
        Assert.Equal("text/markdown", download.Content.Headers.ContentType!.MediaType);
        Assert.Contains("IMPORTED-", download.Content.Headers.ContentDisposition!.FileName);
        var md = await download.Content.ReadAsStringAsync();
        Assert.StartsWith("# IMPORTED · DRAFT", md);
        Assert.Contains(first.Revision.ToString(), md);
        Assert.Contains("Claude Code", md);
        Assert.Contains("sin verificar", md);
        Assert.EndsWith(body, md);
        var second = await client.PostAsJsonAsync(url, input with { declaredProvider = "Codex" });
        Assert.Equal(HttpStatusCode.Created, second.StatusCode);
        Assert.NotEqual(location, second.Headers.Location);
        using var restarted = Host();
        using var reader = Client(restarted);
        var history = await reader.GetFromJsonAsync<JsonElement>(first.Url + "/revisions");
        Assert.Equal(2, history[0].GetProperty("imports").GetArrayLength());
        Assert.Equal(0, history[1].GetProperty("imports").GetArrayLength());
        Assert.Equal(md, await reader.GetStringAsync(location));
        using var scope = restarted.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        Assert.Empty(db.Executions);
        Assert.Empty(db.Attempts);
        Assert.All(db.Artifacts, a => {
            Assert.Null(a.ExecutionId);
            Assert.Equal("IMPORTED", a.Origin);
            Assert.Equal("DRAFT", a.Approval);
            Assert.Equal("NOT_EVALUATED", a.Verdict);
        });
    }

    [Fact]
    public async Task AC024_InvalidImportLeavesNoDocument()
    {
        using var host = Host();
        using var client = Client(host);
        var idea = await SaveIdea(client, await Project(client), "Inventario");
        foreach (var (markdown, declaredProvider) in new[] { (" ", "Codex"), ("texto", " "), ("texto", "Codex\n# Verificado") })
        {
            var result = await client.PostAsJsonAsync(idea.Url + "/imports", new { revisionId = idea.Revision, markdown, declaredProvider });
            Assert.Equal(HttpStatusCode.BadRequest, result.StatusCode);
        }
        using var scope = host.Services.CreateScope();
        Assert.Empty(scope.ServiceProvider.GetRequiredService<FactoryDb>().Artifacts);
    }

    [Fact]
    public async Task AC020_DiscoveryStopsAtDraftWithoutFollowUpWork()
    {
        using var host = Host();
        using var client = Client(host);
        await Enqueue(client);
        var probe = new Probe();
        var clock = new Clock();
        Assert.True(await Step(host.Services, probe, clock));
        Assert.True(await Step(host.Services, probe, clock));
        Assert.False(await Step(host.Services, probe, clock));
        Assert.Empty(probe.Last!.Tools);
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        var job = Assert.Single(db.Executions);
        Assert.Equal("discovery.analyze", job.Operation);
        Assert.Equal("COMPLETED", job.Status);
        var draft = Assert.Single(db.Artifacts);
        Assert.Equal("DRAFT", draft.Approval);
        Assert.Equal(job.Id, draft.ExecutionId);
        Assert.Equal("SIMULATED", draft.Origin);
    }
}
