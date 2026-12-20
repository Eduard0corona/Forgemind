namespace ForgeMind.Application;

public record CreateProject(string? Name);
public record RegisterIdea(string? Name, string? Idea)
{
    public bool IsValid => !string.IsNullOrWhiteSpace(Name) && !string.IsNullOrWhiteSpace(Idea);
}
public record RequestAnalysis(Guid RevisionId, string? Provider, bool? TeamEnabled);
