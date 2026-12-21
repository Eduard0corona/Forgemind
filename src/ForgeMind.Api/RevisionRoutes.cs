using System.Text.Json;
using ForgeMind.Application;
using ForgeMind.Domain;
using ForgeMind.Infrastructure;
using Microsoft.EntityFrameworkCore;

internal static class RevisionRoutes
{
    static IQueryable<Revision> Owned(FactoryDb db, LocalOwner owner) =>
        db.Revisions.AsNoTracking().Where(r => db.Projects.Any(p => p.Id == r.ProjectId && p.OwnerId == owner.Id));

    public static void MapRevisionRoutes(this WebApplication app)
    {
        app.MapGet("/api/projects", async (FactoryDb db, LocalOwner owner, CancellationToken ct) =>
            await db.Projects.Where(p => p.OwnerId == owner.Id).OrderBy(p => p.Name)
                .Select(p => new { projectId = p.Id, p.Name }).ToArrayAsync(ct));

        app.MapGet("/api/projects/{projectId:guid}/ideas", async (Guid projectId, FactoryDb db, LocalOwner owner, CancellationToken ct) =>
        {
            if (!await db.Projects.AnyAsync(p => p.Id == projectId && p.OwnerId == owner.Id, ct)) return Results.NotFound();
            var ideas = await Owned(db, owner).Where(r => r.ProjectId == projectId &&
                !db.Revisions.Any(v => v.IdeaId == r.IdeaId && v.Number > r.Number))
                .OrderBy(r => r.Name).Select(r => new { r.IdeaId, revisionId = r.Id, r.Name, r.Number }).ToArrayAsync(ct);
            return Results.Ok(ideas);
        });

        var revisions = app.MapGroup("/api/ideas/{ideaId:guid}/revisions");
        revisions.MapGet("", History);
        revisions.MapPost("", Save);
        app.MapPost("/api/ideas/{ideaId:guid}/imports", Import);
    }

    static async Task<IResult> Import(Guid ideaId, ImportMarkdown input, HttpRequest request, FactoryDb db, LocalOwner owner, CancellationToken ct)
    {
        if (input.RevisionId == Guid.Empty || string.IsNullOrWhiteSpace(input.Markdown) ||
            input.DeclaredProvider is not ("Claude Code" or "Codex" or "Otro" or "Desconocido"))
            return Results.BadRequest();
        var revision = await Owned(db, owner).SingleOrDefaultAsync(r =>
            r.IdeaId == ideaId && r.Id == input.RevisionId, ct);
        if (revision == null) return Results.NotFound();

        Guid? key = null;
        if (request.Headers.TryGetValue("Idempotency-Key", out var header))
        {
            if (!Guid.TryParse(header, out var parsed) || parsed == Guid.Empty) return Results.BadRequest();
            key = parsed;
        }

        // A manual submission has no run, verified authorship, or inferred verdict.
        var markdown = $"# IMPORTED · DRAFT\n\nRevisión {revision.Id:D} · v{revision.Number}\n\n" +
            $"Motor declarado · {input.DeclaredProvider} (sin verificar)\n\n---\n\n{input.Markdown}";
        var document = new Artifact(Guid.NewGuid(), null, revision.Id, markdown,
            "IMPORTED", input.DeclaredProvider, "NOT_EVALUATED", "DRAFT", DateTimeOffset.UtcNow)
        { ImportProjectId = revision.ProjectId, ImportKey = key };

        Task<Artifact?> FindImport() => db.Artifacts.AsNoTracking().SingleOrDefaultAsync(a =>
            a.ImportProjectId == revision.ProjectId && a.ImportKey == key, ct);

        var existing = key.HasValue ? await FindImport() : null;
        if (existing == null)
        {
            db.Artifacts.Add(document);
            try { await db.SaveChangesAsync(ct); }
            catch (DbUpdateException ex) when (key.HasValue && ex.InnerException is
                Microsoft.Data.Sqlite.SqliteException { SqliteExtendedErrorCode: 2067 } or
                Microsoft.Data.SqlClient.SqlException { Number: 2601 or 2627 })
            {
                // Another request may have committed between the lookup and the insert.
                existing = await FindImport();
                if (existing == null) throw;
            }
        }
        if (existing != null)
        {
            if (existing.RevisionId != revision.Id || existing.DeclaredProvider != input.DeclaredProvider ||
                existing.Markdown != markdown) return Results.Conflict();
            document = existing;
        }
        return Results.Created($"/api/artifacts/{document.Id}", new { artifactId = document.Id,
            document.RevisionId, document.Origin, document.DeclaredProvider, document.Approval });
    }

    static async Task<IResult> History(Guid ideaId, FactoryDb db, LocalOwner owner, CancellationToken ct)
    {
        var revisions = await Owned(db, owner).Where(r => r.IdeaId == ideaId).OrderBy(r => r.Number).ToListAsync(ct);
        if (revisions.Count == 0) return Results.NotFound();
        var jobs = await db.Executions.Where(e => e.OwnerId == owner.Id &&
                db.Revisions.Any(r => r.IdeaId == ideaId && r.Id == e.RevisionId))
            .OrderByDescending(e => e.EnqueuedMs).ThenByDescending(e => e.Id)
            .Select(e => new {
                executionId = e.Id, e.RevisionId, e.Status, e.Reason, e.TeamEnabled,
                artifactId = db.Artifacts.Where(a => a.ExecutionId == e.Id).Select(a => (Guid?)a.Id).FirstOrDefault(),
                verdict = db.Artifacts.Where(a => a.ExecutionId == e.Id).Select(a => a.Verdict).FirstOrDefault()
            }).ToListAsync(ct);
        var lookup = jobs.ToLookup(e => e.RevisionId);
        var imports = await db.Artifacts.Where(a => a.ExecutionId == null && a.Origin == "IMPORTED" &&
                db.Revisions.Any(r => r.Id == a.RevisionId && r.IdeaId == ideaId))
            .Select(a => new { a.RevisionId, artifactId = a.Id, a.Origin, a.DeclaredProvider, a.Approval, a.CreatedUtc })
            .ToListAsync(ct);
        var byRevision = imports.OrderByDescending(a => a.CreatedUtc).ToLookup(a => a.RevisionId);
        return Results.Ok(revisions.Select(r => new {
            revisionId = r.Id, r.ParentId, r.Number, r.Name, idea = r.Body, r.Answers, r.CreatedUtc,
            discovery = r.DiscoveryJson == null ? null : JsonSerializer.Deserialize<DiscoveryBrief>(r.DiscoveryJson, JsonSerializerOptions.Web),
            executions = lookup[r.Id], imports = byRevision[r.Id]
        }));
    }

    static async Task<IResult> Save(Guid ideaId, RefineIdea input, FactoryDb db, LocalOwner owner, CancellationToken ct)
    {
        if (input.BaseRevisionId == Guid.Empty || !new RegisterIdea(input.Name, input.Idea, input.Discovery).IsValid)
            return Results.BadRequest();
        var latest = Owned(db, owner).Where(r => r.IdeaId == ideaId).OrderByDescending(r => r.Number);
        var current = await latest.FirstOrDefaultAsync(ct);
        if (current == null) return Results.NotFound();
        if (current.Id != input.BaseRevisionId) return Results.Conflict(new { currentRevisionId = current.Id });
        var next = new Revision(Guid.NewGuid(), current.ProjectId, ideaId, input.Name!, input.Idea!)
        {
            ParentId = current.Id, Number = current.Number + 1, Answers = input.Answers ?? current.Answers,
            DiscoveryJson = input.Discovery == null ? current.DiscoveryJson :
                JsonSerializer.Serialize(input.Discovery, JsonSerializerOptions.Web)
        };
        db.Revisions.Add(next);
        // The unique (IdeaId, Number) index arbitrates concurrent inserts across API instances.
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateException ex) when (ex.InnerException is
            Microsoft.Data.Sqlite.SqliteException { SqliteExtendedErrorCode: 2067 } or
            Microsoft.Data.SqlClient.SqlException { Number: 2601 or 2627 })
        {
            var winner = await latest.FirstAsync(ct);
            if (winner.Id == current.Id) throw;
            return Results.Conflict(new { currentRevisionId = winner.Id });
        }
        return Results.Created($"/api/ideas/{ideaId}/revisions", new { revisionId = next.Id, next.Number });
    }
}
