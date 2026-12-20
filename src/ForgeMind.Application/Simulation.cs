namespace ForgeMind.Application;

public sealed record SimulationInput(string Name, string Idea, string Template, string[] Tools, int MaxAttempts, bool TeamEnabled);

public interface ISimulationProvider
{
    Task<string> AnalyzeAsync(SimulationInput input, CancellationToken ct);
}
