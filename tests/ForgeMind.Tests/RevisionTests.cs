using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Xunit;

namespace ForgeMind.Tests;

public sealed partial class DiscoveryTests
{
    static Task<HttpResponseMessage> Refine(HttpClient client, string url, Guid basis, string text) =>
        client.PostAsJsonAsync(url + "/revisions", new { baseRevisionId = basis, name = "Test", idea = text, answers = "Piloto con ventas" });

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task AC012_AC018_HistorySurvivesRefinementAndLateCompletion(bool late)
    {
        using var host = Host();
        using var client = Client(host);
        var project = await Project(client);
        var first = await SaveIdea(client, project, "Primera");
        client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
        Assert.Equal(HttpStatusCode.Accepted, (await Analyze(client, first)).StatusCode);
        await ProcessStep(host.Services);
        if (!late) await ProcessStep(host.Services);
        var url = first.Url + "/revisions";
        var before = await client.GetFromJsonAsync<JsonElement>(url);
        string? original = late ? null : await ReadDocument(client, before[0]);

        var response = await Refine(client, first.Url, first.Revision, "Segunda");
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var next = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("revisionId").GetGuid();
        if (late) await ProcessStep(host.Services);
        var history = await client.GetFromJsonAsync<JsonElement>(url);
        Assert.Equal(2, history.GetArrayLength());
        Assert.Equal(first.Revision, history[0].GetProperty("revisionId").GetGuid());
        Assert.Equal("Primera", history[0].GetProperty("idea").GetString());
        Assert.Equal(first.Revision, history[1].GetProperty("parentId").GetGuid());
        Assert.Equal("Piloto con ventas", history[1].GetProperty("answers").GetString());
        Assert.Equal(0, history[1].GetProperty("executions").GetArrayLength());
        var old = await ReadDocument(client, history[0]);
        Assert.Contains("Primera", old);
        Assert.DoesNotContain("Piloto con ventas", old);
        if (!late) Assert.Equal(original, old);
        client.DefaultRequestHeaders.Remove("Idempotency-Key");
        client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
        Assert.Equal(HttpStatusCode.Accepted, (await Analyze(client, (first.Url, next))).StatusCode);
        await ProcessStep(host.Services);
        await ProcessStep(host.Services);
        using var restarted = Host();
        using var reader = Client(restarted);
        history = await reader.GetFromJsonAsync<JsonElement>(url);
        Assert.Equal(old, await ReadDocument(reader, history[0]));
        Assert.Contains("Piloto con ventas", await ReadDocument(reader, history[1]));
        var list = await reader.GetFromJsonAsync<JsonElement>($"/api/projects/{project}/ideas");
        Assert.Equal(next, list[0].GetProperty("revisionId").GetGuid());
        var current = await reader.GetFromJsonAsync<JsonElement>(first.Url);
        Assert.Equal(next, current.GetProperty("revisionId").GetGuid());
    }

    static Task<string> ReadDocument(HttpClient client, JsonElement revision) =>
        client.GetStringAsync("/api/artifacts/" + revision.GetProperty("executions")[0].GetProperty("artifactId").GetGuid());

    [Fact]
    public async Task AC023_ConcurrentEditsHaveOneWinnerAndPreserveOwnership()
    {
        using var host = Host();
        using var client = Client(host);
        var project = await Project(client);
        var first = await SaveIdea(client, project, "Base");
        var results = await Task.WhenAll(Refine(client,first.Url,first.Revision,"A"), Refine(client,first.Url,first.Revision,"B"));
        var winner = Assert.Single(results, r => r.StatusCode == HttpStatusCode.Created);
        var stale = Assert.Single(results, r => r.StatusCode == HttpStatusCode.Conflict);
        var current = (await winner.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("revisionId").GetGuid();
        Assert.Equal(current, (await stale.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("currentRevisionId").GetGuid());
        Assert.Equal(2, (await client.GetFromJsonAsync<JsonElement>(first.Url + "/revisions")).GetArrayLength());
        using var other = Client(host, bob);
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync(first.Url + "/revisions")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync($"/api/projects/{project}/ideas")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await Refine(other,first.Url,current,"C")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await Refine(client,first.Url,current," ")).StatusCode);
    }
}
