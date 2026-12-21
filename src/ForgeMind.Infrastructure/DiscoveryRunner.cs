using System.Text.Json;
using ForgeMind.Application;
using ForgeMind.Domain;
using Microsoft.EntityFrameworkCore;

namespace ForgeMind.Infrastructure;

public sealed class DiscoveryRunner(FactoryDb db, ISimulationProvider provider, TimeProvider clock)
{
    const int MaxAttempts = 2;
    const long LeaseMs = 60000;
    long Now => clock.GetUtcNow().ToUnixTimeMilliseconds();

    IQueryable<Analysis> Available(long now) => db.Executions.AsNoTracking().Where(e =>
        e.Operation == "discovery.analyze" && e.Provider == "Mock" &&
        (e.Status == "QUEUED" || e.Status == "RUNNING" || e.Status == "RETRY_PENDING" || e.Status == "VALIDATING") &&
        (e.LeaseUntilMs == null || e.LeaseUntilMs <= now));

    // Compare the lease token on every write, including recovery after an expired lease.
    IQueryable<Analysis> Owned(Analysis job)
    {
        var now = Now;
        return db.Executions.Where(e => e.Id == job.Id && e.LeaseToken == job.LeaseToken &&
            e.LeaseUntilMs > now && e.Status == job.Status);
    }

    public async Task<bool> StepAsync(CancellationToken ct = default)
    {
        var item = await Available(Now).OrderBy(e => e.EnqueuedMs).ThenBy(e => e.Id)
            .FirstOrDefaultAsync(ct);
        if (item is null) return false;
        var token = Guid.NewGuid();
        bool validate = item.Status == "VALIDATING";
        bool exhausted = !validate && item.AttemptCount >= MaxAttempts;
        int number = validate || exhausted ? item.AttemptCount : item.AttemptCount + 1;
        string next = validate ? "VALIDATING" : exhausted ? "FAILED" : "RUNNING";
        long deadline;
        await using (var tx = await db.Database.BeginTransactionAsync(ct))
        {
            var now = Now;
            deadline = now + LeaseMs;
            var affected = await Available(now).Where(e => e.Id == item.Id &&
                e.Status == item.Status && e.AttemptCount == item.AttemptCount && e.LeaseToken == item.LeaseToken)
                .ExecuteUpdateAsync(s => s.SetProperty(e => e.LeaseToken, exhausted ? (Guid?)null : token)
                    .SetProperty(e => e.LeaseUntilMs, exhausted ? (long?)null : deadline)
                    .SetProperty(e => e.Status, next)
                    .SetProperty(e => e.Reason, exhausted ? "ATTEMPTS_EXHAUSTED" : null)
                    .SetProperty(e => e.AttemptCount, number), ct);
            // The UPDATE may have waited on a lock. Discard a stale claim, including its attempt.
            if (affected == 0 || Now >= deadline) return false;
            if (item.Status == "RUNNING")
                await db.Attempts.Where(a => a.ExecutionId == item.Id && a.Number == item.AttemptCount)
                    .ExecuteUpdateAsync(s => s.SetProperty(a => a.Stage, "EXPIRED"), ct);
            if (!validate && !exhausted)
            {
                db.Attempts.Add(new Attempt(item.Id, number, "RUNNING", clock.GetUtcNow()));
                await db.SaveChangesAsync(ct);
            }
            if (Now >= deadline) return false;
            await tx.CommitAsync(ct);
        }
        if (exhausted || Now >= deadline) return true;
        var job = item with { AttemptCount = number, LeaseToken = token, LeaseUntilMs = deadline, Status = next };
        if (validate)
        {
            var saved = await db.Attempts.AsNoTracking().SingleAsync(a =>
                a.ExecutionId == job.Id && a.Number == number, ct);
            await FinishAsync(job, saved.Response, saved.Verdict, MarkdownValidator.Validate(saved.Response), ct);
            return true;
        }

        // No database transaction remains open while the provider is running.
        SimulationResult response;
        try
        {
            var data = JsonSerializer.Deserialize<SimulationInput>(job.InputJson, JsonSerializerOptions.Web);
            if (data is null || string.IsNullOrWhiteSpace(data.Idea) || string.IsNullOrWhiteSpace(data.Name)
                || data.Template != "discovery-v2") throw new JsonException();
            if (Now >= deadline) return true;
            response = await provider.AnalyzeAsync(data with
                {
                    Tools = [], MaxAttempts = MaxAttempts, TeamEnabled = job.TeamEnabled,
                    CorrectionReason = item.Status == "RETRY_PENDING" && item.Reason != "SIMULATION_FAILED"
                        ? item.Reason : null
                }, ct);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
        catch (Exception)
        {
            await FinishAsync(job, null, null, "SIMULATION_FAILED", ct);
            return true;
        }
        await FinishAsync(job, response.Markdown, response.Verdict, null, ct);
        return true;
    }

    async Task FinishAsync(Analysis job, string? response, string? verdict, string? error, CancellationToken ct)
    {
        bool complete = error is null && job.Status == "VALIDATING";
        var next = error != null ? (job.AttemptCount < MaxAttempts ? "RETRY_PENDING" : "FAILED")
            : complete ? "COMPLETED" : "VALIDATING";
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        var affected = await Owned(job).ExecuteUpdateAsync(s => s
            .SetProperty(e => e.Status, next).SetProperty(e => e.Reason, error)
            .SetProperty(e => e.LeaseToken, (Guid?)null).SetProperty(e => e.LeaseUntilMs, (long?)null), ct);
        // The query parameter was sampled before the SQL round trip. Check again
        // under the write lock. Disposing without commit rolls back the status change.
        if (affected == 0 || job.LeaseUntilMs is not long deadline || Now >= deadline) return;
        var updated = await db.Attempts.Where(a => a.ExecutionId == job.Id && a.Number == job.AttemptCount)
            .ExecuteUpdateAsync(s => s.SetProperty(a => a.Response, response).SetProperty(a => a.Verdict, verdict)
                .SetProperty(a => a.ValidationErrors, error).SetProperty(a => a.Stage, next), ct);
        if (updated != 1) throw new InvalidOperationException("Missing attempt.");
        if (complete)
        {
            var markdown = $"# SIMULATED · DRAFT\n\nRevisión {job.RevisionId:D}\n\n{response}";
            db.Artifacts.Add(new Artifact(Guid.NewGuid(), job.Id, job.RevisionId, markdown,
                "SIMULATED", job.Provider, verdict ?? "NOT_EVALUATED", "DRAFT", clock.GetUtcNow()));
            await db.SaveChangesAsync(ct);
        }
        if (Now >= deadline) return;
        await tx.CommitAsync(ct);
    }
}
