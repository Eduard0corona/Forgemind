namespace ForgeMind.Application;

public sealed record SimulationInput(string Name, string Idea, string Template, string[] Tools, int MaxAttempts, bool TeamEnabled, DiscoveryBrief? Discovery = null)
{
    public string? CorrectionReason { get; init; }
    public string? Answers { get; init; }
}

public sealed record SimulationResult(string Markdown, string Verdict);

public interface ISimulationProvider
{
    Task<SimulationResult> AnalyzeAsync(SimulationInput input, CancellationToken ct);
}
