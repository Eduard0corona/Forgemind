using System.Text.Json;
using ForgeMind.Domain;
using ForgeMind.Application;
using ForgeMind.Infrastructure;
using Microsoft.EntityFrameworkCore;

const string analysisOperation = "discovery.analyze";
var builder = WebApplication.CreateBuilder(args);
builder.Services.AddDbContext<FactoryDb>((services, options) =>
{
    var config = services.GetRequiredService<IConfiguration>();
    var connection = config.GetConnectionString("Factory");
    switch (config["Storage"] ?? "Sqlite")
    {
        case "Sqlite": options.UseSqlite(connection ?? "Data Source=ForgeMind-A07.db"); break;
        case "SqlServer": options.UseSqlServer(connection ?? throw new InvalidOperationException("Missing Factory connection")); break;
        default: throw new InvalidOperationException("Unknown storage");
    }
});
builder.Services.AddScoped<LocalOwner>();
var app = builder.Build();
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
    if (db.Database.IsSqlite()) await db.Database.EnsureCreatedAsync();
}

// Local prototype only. Bind a configured credential to one stable owner.
var users = app.Configuration.GetSection("LocalUsers").GetChildren()
    .Where(u => u.Value is { Length: >= 32 } && Guid.TryParseExact(u.Key, "D", out var id)
        && id != Guid.Empty && u.Key.Length == 36)
    .Select(u => (Id: Guid.Parse(u.Key), Authorization: "Bearer " + u.Value)).ToArray();
app.Use(async (context, next) =>
{
    if (context.Connection.RemoteIpAddress is { } ip && !System.Net.IPAddress.IsLoopback(ip))
    {
        context.Response.StatusCode = 403;
        return;
    }
    var authorization = context.Request.Headers.Authorization.ToString();
    var owners = users.Where(u => authorization.Equals(u.Authorization, StringComparison.Ordinal)).Take(2).ToArray();
    if (owners.Length != 1)
    {
        context.Response.StatusCode = 401;
        return;
    }
    context.RequestServices.GetRequiredService<LocalOwner>().Id = owners[0].Id;
    await next();
});

app.MapPost("/api/projects", async (CreateProject input, FactoryDb db, LocalOwner owner, CancellationToken ct) =>
{
    if (string.IsNullOrWhiteSpace(input.Name)) return Results.BadRequest();
    var project = new Project(Guid.NewGuid(), owner.Id, input.Name.Trim());
    db.Projects.Add(project);
    await db.SaveChangesAsync(ct);
    return Results.Created($"/api/projects/{project.Id}", new { projectId = project.Id });
});

app.MapPost("/api/projects/{projectId:guid}/ideas", async (Guid projectId, RegisterIdea input, FactoryDb db, LocalOwner owner, CancellationToken ct) =>
{
    if (!input.IsValid) return Results.BadRequest();
    if (!await db.Projects.AnyAsync(p => p.Id == projectId && p.OwnerId == owner.Id, ct)) return Results.NotFound();
    var idea = new Idea(Guid.NewGuid(), projectId);
    var revision = new Revision(Guid.NewGuid(), projectId, idea.Id, input.Name!, input.Idea!)
    {
        DiscoveryJson = input.Discovery is null ? null : JsonSerializer.Serialize(input.Discovery, JsonSerializerOptions.Web)
    };
    db.AddRange(idea, revision);
    await db.SaveChangesAsync(ct);
    return Results.Created($"/api/ideas/{idea.Id}", new { ideaId = idea.Id, revisionId = revision.Id });
});

app.MapGet("/api/projects/{id:guid}", async (Guid id, FactoryDb db, LocalOwner owner, CancellationToken ct) =>
    await db.Projects.AsNoTracking().SingleOrDefaultAsync(p => p.Id == id && p.OwnerId == owner.Id, ct) is { } project
        ? Results.Ok(new { projectId = project.Id, project.Name })
        : Results.NotFound());

app.MapGet("/api/ideas/{id:guid}", async (Guid id, FactoryDb db, LocalOwner owner, CancellationToken ct) =>
{
    var saved = await db.Revisions.AsNoTracking().Where(r => r.IdeaId == id &&
        db.Projects.Any(p => p.Id == r.ProjectId && p.OwnerId == owner.Id))
        .OrderByDescending(r => r.Number).FirstOrDefaultAsync(ct);
    return saved is null ? Results.NotFound() : Results.Ok(new
    {
        ideaId = saved.IdeaId, revisionId = saved.Id, saved.Name, idea = saved.Body,
        saved.Number, saved.Answers, discovery = ReadBrief(saved)
    });
});

app.MapPost("/api/ideas/{ideaId:guid}/analyses", async (Guid ideaId, RequestAnalysis input, HttpRequest request, FactoryDb db, LocalOwner owner, CancellationToken ct) =>
{
    if (!Guid.TryParse(request.Headers["Idempotency-Key"], out var key) || key == Guid.Empty ||
        input.RevisionId == Guid.Empty || string.IsNullOrWhiteSpace(input.Provider) ||
        input.TeamEnabled is not bool teamEnabled)
        return Results.BadRequest();
    var revision = await db.Revisions.AsNoTracking().SingleOrDefaultAsync(r =>
        r.Id == input.RevisionId && r.IdeaId == ideaId &&
        db.Projects.Any(p => p.Id == r.ProjectId && p.OwnerId == owner.Id), ct);
    if (revision is null)
        return Results.NotFound();
    Task<Analysis?> FindExisting() => db.Executions.AsNoTracking()
        .SingleOrDefaultAsync(e => e.OwnerId == owner.Id && e.ProjectId == revision.ProjectId &&
            e.Operation == analysisOperation && e.RequestKey == key, ct);

    var job = await FindExisting();
    if (job is null)
    {
        if (input.Provider != "Mock") return Results.BadRequest();
        var snapshot = System.Text.Json.JsonSerializer.Serialize(new
        {
            name = revision.Name, idea = revision.Body, template = "discovery-v2", answers = revision.Answers,
            discovery = ReadBrief(revision),
            tools = Array.Empty<string>(), maxAttempts = 2
        });
        job = new Analysis(Guid.NewGuid(), owner.Id, revision.ProjectId, analysisOperation,
            snapshot, input.RevisionId, key, input.Provider, teamEnabled, DateTimeOffset.UtcNow, "QUEUED");
        db.Add(job);
        try
        {
            await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (ex.InnerException is
            Microsoft.Data.Sqlite.SqliteException { SqliteExtendedErrorCode: 2067 } or
            Microsoft.Data.SqlClient.SqlException { Number: 2601 or 2627 })
        {
            // Another request may have committed the same key after our first read.
            db.Entry(job).State = EntityState.Detached;
            job = await FindExisting();
            if (job is null) throw;
        }
    }
    if (job.RevisionId != input.RevisionId || job.TeamEnabled != teamEnabled || job.Provider != input.Provider)
        return Results.Conflict();
    return Results.Accepted($"/api/executions/{job.Id}", new { executionId = job.Id, job.RevisionId });
});

app.MapGet("/api/executions/{id:guid}", async (Guid id, FactoryDb db, LocalOwner owner, CancellationToken ct) =>
{
    var state = await db.Executions.Where(e => e.Id == id && e.OwnerId == owner.Id)
        .Select(e => new
        {
            executionId = e.Id, e.RevisionId, e.Status, e.Reason, e.AttemptCount,
            verdict = db.Artifacts.Where(a => a.ExecutionId == e.Id).Select(a => a.Verdict).FirstOrDefault(),
            artifactId = db.Artifacts.Where(a => a.ExecutionId == e.Id).Select(a => (Guid?)a.Id).FirstOrDefault()
        }).SingleOrDefaultAsync(ct);
    return state is null ? Results.NotFound() : Results.Ok(state);
});

app.MapGet("/api/artifacts/{id:guid}", async (Guid id, FactoryDb db, LocalOwner owner, CancellationToken ct) =>
{
    var result = await db.Artifacts.AsNoTracking().SingleOrDefaultAsync(a => a.Id == id &&
        db.Revisions.Any(r => r.Id == a.RevisionId &&
            db.Projects.Any(p => p.Id == r.ProjectId && p.OwnerId == owner.Id)), ct);
    return result is null ? Results.NotFound() : Results.File(
        System.Text.Encoding.UTF8.GetBytes(result.Markdown), "text/markdown; charset=utf-8", $"{result.Origin}-{id}.md");
});

app.MapRevisionRoutes();
app.Run();

static DiscoveryBrief? ReadBrief(Revision revision) => revision.DiscoveryJson is null ? null
    : JsonSerializer.Deserialize<DiscoveryBrief>(revision.DiscoveryJson, JsonSerializerOptions.Web);
public partial class Program { }

internal sealed class LocalOwner
{
    public Guid Id { get; set; }
}
