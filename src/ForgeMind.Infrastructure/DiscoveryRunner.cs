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
        var now = Now;
        bool validate = item.Status == "VALIDATING";
        bool exhausted = !validate && item.AttemptCount >= MaxAttempts;
        int number = validate || exhausted ? item.AttemptCount : item.AttemptCount + 1;
        string next = validate ? "VALIDATING" : exhausted ? "FAILED" : "RUNNING";
        await using (var tx = await db.Database.BeginTransactionAsync(ct))
        {
            var affected = await Available(now).Where(e => e.Id == item.Id &&
                e.Status == item.Status && e.AttemptCount == item.AttemptCount && e.LeaseToken == item.LeaseToken)
                .ExecuteUpdateAsync(s => s.SetProperty(e => e.LeaseToken, exhausted ? (Guid?)null : token)
                    .SetProperty(e => e.LeaseUntilMs, exhausted ? (long?)null : now + LeaseMs)
                    .SetProperty(e => e.Status, next)
                    .SetProperty(e => e.Reason, exhausted ? "ATTEMPTS_EXHAUSTED" : null)
                    .SetProperty(e => e.AttemptCount, number), ct);
            if (affected == 0) return false;
            if (item.Status == "RUNNING")
                await db.Attempts.Where(a => a.ExecutionId == item.Id && a.Number == item.AttemptCount)
                    .ExecuteUpdateAsync(s => s.SetProperty(a => a.Stage, "EXPIRED"), ct);
            if (!validate && !exhausted)
            {
                db.Attempts.Add(new Attempt(item.Id, number, "RUNNING", clock.GetUtcNow()));
                await db.SaveChangesAsync(ct);
            }
            await tx.CommitAsync(ct);
        }
        if (exhausted) return true;
        var job = item with { AttemptCount = number, LeaseToken = token, Status = next };
        if (validate)
        {
            var saved = await db.Attempts.AsNoTracking().SingleAsync(a =>
                a.ExecutionId == job.Id && a.Number == number, ct);
            await FinishAsync(job, saved.Response, string.IsNullOrWhiteSpace(saved.Response)
                ? "EMPTY_RESPONSE" : null, ct);
            return true;
        }

        // No database transaction remains open while the provider is running.
        string response;
        try
        {
            var data = JsonSerializer.Deserialize<SimulationInput>(job.InputJson, JsonSerializerOptions.Web);
            if (data is null || string.IsNullOrWhiteSpace(data.Idea) || string.IsNullOrWhiteSpace(data.Name)
                || data.Template != "discovery-v1") throw new JsonException();
            response = await provider.AnalyzeAsync(data with
                { Tools = [], MaxAttempts = MaxAttempts, TeamEnabled = job.TeamEnabled }, ct);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
        catch (Exception)
        {
            await FinishAsync(job, null, "SIMULATION_FAILED", ct);
            return true;
        }
        await FinishAsync(job, response, null, ct);
        return true;
    }

    async Task FinishAsync(Analysis job, string? response, string? error, CancellationToken ct)
    {
        bool complete = error is null && job.Status == "VALIDATING";
        var next = error != null ? (job.AttemptCount < MaxAttempts ? "RETRY_PENDING" : "FAILED")
            : complete ? "COMPLETED" : "VALIDATING";
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        var affected = await Owned(job).ExecuteUpdateAsync(s => s
            .SetProperty(e => e.Status, next).SetProperty(e => e.Reason, error)
            .SetProperty(e => e.LeaseToken, (Guid?)null).SetProperty(e => e.LeaseUntilMs, (long?)null), ct);
        if (affected == 0) return;
        var updated = await db.Attempts.Where(a => a.ExecutionId == job.Id && a.Number == job.AttemptCount)
            .ExecuteUpdateAsync(s => s.SetProperty(a => a.Response, response)
                .SetProperty(a => a.ValidationErrors, error).SetProperty(a => a.Stage, next), ct);
        if (updated != 1) throw new InvalidOperationException("Missing attempt.");
        if (complete)
        {
            var markdown = $"# SIMULATED · DRAFT\n\nRevisión {job.RevisionId:D}\n\n{response}";
            db.Artifacts.Add(new Artifact(Guid.NewGuid(), job.Id, job.RevisionId, markdown,
                "SIMULATED", job.Provider, "NOT_EVALUATED", "DRAFT", clock.GetUtcNow()));
            await db.SaveChangesAsync(ct);
        }
        await tx.CommitAsync(ct);
    }
}
