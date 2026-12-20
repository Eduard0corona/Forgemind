using ForgeMind.Domain;
using ForgeMind.Application;
using ForgeMind.Infrastructure;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddDbContext<FactoryDb>((services, options) =>
{
    var config = services.GetRequiredService<IConfiguration>();
    var connection = config.GetConnectionString("Factory");
    switch (config["Storage"] ?? "Sqlite")
    {
        case "Sqlite": options.UseSqlite(connection ?? "Data Source=ForgeMind.db"); break;
        case "SqlServer": options.UseSqlServer(connection ?? throw new InvalidOperationException("Missing Factory connection")); break;
        default: throw new InvalidOperationException("Unknown storage");
    }
});
var app = builder.Build();
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
    if (db.Database.IsSqlite()) await db.Database.EnsureCreatedAsync();
}

// A01 is a local, single-user prototype. Do not expose through a reverse proxy.
app.Use(async (context, next) =>
{
    if (context.Connection.RemoteIpAddress is { } ip && !System.Net.IPAddress.IsLoopback(ip))
    {
        context.Response.StatusCode = 403;
        return;
    }
    await next();
});

app.MapPost("/api/projects", async (CreateProject input, FactoryDb db, CancellationToken ct) =>
{
    if (string.IsNullOrWhiteSpace(input.Name)) return Results.BadRequest();
    var project = new Project(Guid.NewGuid(), input.Name.Trim());
    db.Projects.Add(project);
    await db.SaveChangesAsync(ct);
    return Results.Created($"/api/projects/{project.Id}", new { projectId = project.Id });
});

app.MapPost("/api/projects/{projectId:guid}/ideas", async (Guid projectId, RegisterIdea input, FactoryDb db, CancellationToken ct) =>
{
    if (!input.IsValid) return Results.BadRequest();
    if (!await db.Projects.AnyAsync(p => p.Id == projectId, ct)) return Results.NotFound();
    var idea = new Idea(Guid.NewGuid(), projectId);
    var revision = new Revision(Guid.NewGuid(), idea.Id, input.Name!, input.Idea!);
    db.AddRange(idea, revision);
    await db.SaveChangesAsync(ct);
    return Results.Created($"/api/ideas/{idea.Id}", new { ideaId = idea.Id, revisionId = revision.Id });
});

app.MapGet("/api/projects/{id:guid}", async (Guid id, FactoryDb db, CancellationToken ct) =>
    await db.Projects.AsNoTracking().SingleOrDefaultAsync(p => p.Id == id, ct) is { } project
        ? Results.Ok(new { projectId = project.Id, project.Name })
        : Results.NotFound());

app.MapGet("/api/ideas/{id:guid}", async (Guid id, FactoryDb db, CancellationToken ct) =>
{
    // A01 has one initial revision per idea. A06 will track the current revision explicitly.
    var saved = await db.Revisions.AsNoTracking().SingleOrDefaultAsync(r => r.IdeaId == id, ct);
    return saved is null ? Results.NotFound() : Results.Ok(new
    {
        ideaId = saved.IdeaId, revisionId = saved.Id, saved.Name, idea = saved.Body
    });
});

app.MapPost("/api/ideas/{ideaId:guid}/analyses", async (Guid ideaId, RequestAnalysis input, HttpRequest request, FactoryDb db, CancellationToken ct) =>
{
    if (!Guid.TryParse(request.Headers["Idempotency-Key"], out var key) || key == Guid.Empty || input.Provider != "Mock")
        return Results.BadRequest();
    if (!await db.Revisions.AnyAsync(r => r.Id == input.RevisionId && r.IdeaId == ideaId, ct))
        return Results.NotFound();
    Task<Analysis?> FindExisting() => db.Executions.AsNoTracking()
        .SingleOrDefaultAsync(e => e.RevisionId == input.RevisionId && e.RequestKey == key, ct);

    var job = await FindExisting();
    if (job is null)
    {
        job = new Analysis(Guid.NewGuid(), input.RevisionId, key, input.Provider, input.TeamEnabled, DateTimeOffset.UtcNow, "QUEUED");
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
    if (job.TeamEnabled != input.TeamEnabled) return Results.Conflict();
    return Results.Accepted($"/api/executions/{job.Id}", new { executionId = job.Id, job.RevisionId });
});

app.MapGet("/api/executions/{id:guid}", async (Guid id, FactoryDb db, CancellationToken ct) =>
    await db.Executions.AsNoTracking().SingleOrDefaultAsync(e => e.Id == id, ct) is { } job
        ? Results.Ok(new { executionId = job.Id, job.RevisionId, job.Status })
        : Results.NotFound());

app.Run();
public partial class Program { }
