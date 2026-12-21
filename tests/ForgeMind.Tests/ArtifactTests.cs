using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using ForgeMind.Infrastructure;
using ForgeMind.Domain;
using Microsoft.AspNetCore.Hosting;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Storage;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace ForgeMind.Tests;

public sealed partial class DiscoveryTests
{
    static string InitialSql() => File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "../../../../../infra/initial.sql"));

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void AC024_SqlServerArtifactConstraints(bool fromScript)
    {
        using var db = LocalDb();
        var sql = fromScript ? InitialSql() : db.Database.GenerateCreateScript();
        var table = sql.Split("CREATE TABLE [Artifacts] (")[1].Split(");")[0];
        Assert.Contains("[ExecutionId] uniqueidentifier NULL", table);
        Assert.Contains("FOREIGN KEY ([ImportProjectId], [RevisionId]) REFERENCES [Revisions] ([ProjectId], [Id])", table);
        if (fromScript)
        {
            static string[] Definitions(string ddl)
            {
                var block = ddl.Split("CREATE TABLE [Artifacts] (")[1].Split(");")[0];
                return block.Split('\n').Concat(ddl.Split('\n').Where(line => line.Contains(" ON [Artifacts] ")))
                    .Select(line => line.Trim().TrimEnd(',')).Where(line => line.Length != 0)
                    .Order(StringComparer.Ordinal).ToArray();
            }
            Assert.Equal(Definitions(db.Database.GenerateCreateScript()), Definitions(sql));
        }
        Assert.Contains("CREATE UNIQUE INDEX [IX_Artifacts_ImportProjectId_ImportKey] ON [Artifacts] ([ImportProjectId], [ImportKey]) WHERE [ImportKey] IS NOT NULL", sql);
        Assert.Contains("FOREIGN KEY ([RevisionId]) REFERENCES [Revisions] ([Id])", sql);
        Assert.Contains("CREATE UNIQUE INDEX [IX_Artifacts_ExecutionId] ON [Artifacts] ([ExecutionId]) WHERE [ExecutionId] IS NOT NULL", sql);
        Assert.Contains("FOREIGN KEY ([ExecutionId], [RevisionId]) REFERENCES [Executions] ([Id], [RevisionId])", sql);
    }

    // One entry per column, constraint and index ("Artifacts: CONSTRAINT ..."), with whitespace normalized, so the
    // comparison ignores the order of the clauses but not their content or names.
    static HashSet<string> Ddl(string sql)
    {
        static string Clean(string text) => System.Text.RegularExpressions.Regex.Replace(text, @"\s+", " ").Trim();
        var entries = new HashSet<string>();
        foreach (var statement in System.Text.RegularExpressions.Regex.Replace(sql, @"(?m)^\s*GO\s*$", "")
            .Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            var table = System.Text.RegularExpressions.Regex.Match(statement, @"^CREATE TABLE \[(\w+)\] \((.*)\)$",
                System.Text.RegularExpressions.RegexOptions.Singleline);
            if (!table.Success) { entries.Add(Clean(statement)); continue; }
            foreach (var line in table.Groups[2].Value.Split('\n'))
                if (Clean(line).TrimEnd(',') is { Length: > 0 } clause) entries.Add($"{table.Groups[1].Value}: {clause}");
        }
        return entries;
    }

    // The whole script, not only Artifacts: infra/initial.sql is the schema the README tells SQL Server users to apply, so
    // it must hold exactly what EF Core generates for SQL Server (every table, key, foreign key and index).
    [Fact]
    public void CR018_InitialSqlMatchesTheWholeSqlServerModel()
    {
        using var db = LocalDb();
        var model = Ddl(db.Database.GenerateCreateScript());
        var script = Ddl(InitialSql());
        Assert.Empty(model.Except(script));
        Assert.Empty(script.Except(model));
        Assert.Contains("Artifacts: CONSTRAINT [FK_Artifacts_Revisions_ImportProjectId_RevisionId] FOREIGN KEY " +
            "([ImportProjectId], [RevisionId]) REFERENCES [Revisions] ([ProjectId], [Id])", script);
        Assert.Contains("CREATE UNIQUE INDEX [IX_Artifacts_ImportProjectId_ImportKey] ON [Artifacts] ([ImportProjectId], " +
            "[ImportKey]) WHERE [ImportKey] IS NOT NULL", script);
        Assert.Contains("CREATE UNIQUE INDEX [IX_Artifacts_ExecutionId] ON [Artifacts] ([ExecutionId]) " +
            "WHERE [ExecutionId] IS NOT NULL", script);
    }

    [Fact]
    public async Task AC024_StorageAllowsManyImportsButOnlyOneArtifactPerExecution()
    {
        var options = new DbContextOptionsBuilder<FactoryDb>();
        if (sql)
        {
            var connection = new Microsoft.Data.SqlClient.SqlConnectionStringBuilder(sqlConnection)
                { InitialCatalog = $"ForgeMind_Script_{Guid.NewGuid():N}" };
            options.UseSqlServer(connection.ConnectionString);
        }
        else options.UseSqlite("Data Source=:memory:");
        using var db = new FactoryDb(options.Options);
        if (sql) await db.GetService<IRelationalDatabaseCreator>().CreateAsync();
        try
        {
            if (sql)
            {
                foreach (var batch in System.Text.RegularExpressions.Regex.Split(InitialSql(), @"(?m)^GO\s*$"))
                    if (!string.IsNullOrWhiteSpace(batch)) await db.Database.ExecuteSqlRawAsync(batch);
            }
            else
            {
                await db.Database.OpenConnectionAsync();
                await db.Database.EnsureCreatedAsync();
            }
            var project = new Project(Guid.NewGuid(), aliceId, "Factory");
            var idea = new Idea(Guid.NewGuid(), project.Id);
            var revision = new Revision(Guid.NewGuid(), project.Id, idea.Id, "Pedidos", "Texto");
            var run = new Analysis(Guid.NewGuid(), aliceId, project.Id, "discovery.analyze", "{}", revision.Id,
                Guid.NewGuid(), "Fake", false, DateTimeOffset.UtcNow, "COMPLETED");
            var imported = new Artifact(Guid.NewGuid(), null, revision.Id, "Texto", "IMPORTED", "Otro",
                "NOT_EVALUATED", "DRAFT", DateTimeOffset.UtcNow);
            var executed = imported with { Id = Guid.NewGuid(), ExecutionId = run.Id, Origin = "SIMULATED" };
            db.AddRange(project, idea, revision, run, imported, imported with { Id = Guid.NewGuid() }, executed);
            await db.SaveChangesAsync();
            Assert.Equal(3, await db.Artifacts.CountAsync());
            var keyed = imported with { Id = Guid.NewGuid(), ImportProjectId = project.Id, ImportKey = Guid.NewGuid() };
            db.Add(keyed);
            await db.SaveChangesAsync();
            foreach (var original in new[] { executed, keyed })
            {
                db.ChangeTracker.Clear();
                db.Add(original with { Id = Guid.NewGuid() });
                var error = await Assert.ThrowsAsync<DbUpdateException>(() => db.SaveChangesAsync());
                Assert.True(error.InnerException is Microsoft.Data.Sqlite.SqliteException { SqliteExtendedErrorCode: 2067 }
                    or Microsoft.Data.SqlClient.SqlException { Number: 2601 or 2627 });
            }
        }
        finally
        {
            if (sql) await db.Database.EnsureDeletedAsync();
        }
    }

    [Fact]
    public async Task AC024_ImportRetriesAreScopedToProjectAndPayload()
    {
        var gate = new InsertGate<Artifact>();
        using var original = Host();
        using var host = original.WithWebHostBuilder(b => b.ConfigureServices(services =>
            services.ConfigureDbContext<FactoryDb>(o => o.AddInterceptors(gate))));
        using var client = Client(host);
        var project = await Project(client);
        var idea = await SaveIdea(client, project, "Pedidos");
        var other = await SaveIdea(client, project, "Otro");
        var input = new { revisionId = idea.Revision, markdown = "Café", declaredProvider = "Codex" };
        var url = idea.Url + "/imports";
        const string header = "Idempotency-Key";
        var key = Guid.NewGuid().ToString();
        client.DefaultRequestHeaders.Add(header, key);
        var responses = await Task.WhenAll(client.PostAsJsonAsync(url, input), client.PostAsJsonAsync(url, input));
        Assert.All(responses, r => Assert.Equal(HttpStatusCode.Created, r.StatusCode));
        Assert.Equal(responses[0].Headers.Location, responses[1].Headers.Location);
        Assert.Equal(await responses[0].Content.ReadAsStringAsync(), await responses[1].Content.ReadAsStringAsync());
        var retry = await client.PostAsJsonAsync(url, input);
        Assert.Equal(HttpStatusCode.Created, retry.StatusCode);
        Assert.Equal(responses[0].Headers.Location, retry.Headers.Location);
        using var stranger = Client(host, bob);
        stranger.DefaultRequestHeaders.Add(header, key);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PostAsJsonAsync(url, input)).StatusCode);
        foreach (var change in new[] { input with { markdown = "Café " }, input with { declaredProvider = "Otro" } })
            Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync(url, change)).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync(other.Url + "/imports",
            input with { revisionId = other.Revision })).StatusCode);
        var separate = await SaveIdea(client, await Project(client), "Independiente");
        Assert.Equal(HttpStatusCode.Created, (await client.PostAsJsonAsync(separate.Url + "/imports",
            input with { revisionId = separate.Revision })).StatusCode);
        client.DefaultRequestHeaders.Remove(header);
        client.DefaultRequestHeaders.Add(header, "invalid");
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync(url, input)).StatusCode);
        using var scope = host.Services.CreateScope();
        Assert.Equal(2, await scope.ServiceProvider.GetRequiredService<FactoryDb>().Artifacts.CountAsync());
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
