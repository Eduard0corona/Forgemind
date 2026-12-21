namespace ForgeMind.Application;

public record CreateProject(string? Name);
public sealed record DiscoveryBrief(
    string? Actor = null, string? Action = null, string? SuccessMetric = null,
    string? RequiredCloud = null, string? ProposedCloud = null,
    decimal? MonthlyBudgetMxn = null, decimal? MinimumMonthlyCostMxn = null,
    string? UnverifiedClaim = null);

public record RegisterIdea(string? Name, string? Idea, DiscoveryBrief? Discovery = null)
{
    public bool IsValid => !string.IsNullOrWhiteSpace(Name) && !string.IsNullOrWhiteSpace(Idea)
        && Discovery?.MonthlyBudgetMxn is not < 0 && Discovery?.MinimumMonthlyCostMxn is not < 0;
}
public record RequestAnalysis(Guid RevisionId, string? Provider, bool? TeamEnabled);
public record ImportMarkdown(Guid RevisionId, string? Markdown, string? DeclaredProvider);
public record RefineIdea(Guid BaseRevisionId, string? Name, string? Idea, string? Answers, DiscoveryBrief? Discovery = null);
