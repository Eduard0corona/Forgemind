namespace ForgeMind.Domain;

public sealed record Project(Guid Id, Guid OwnerId, string Name);
public sealed record Idea(Guid Id, Guid ProjectId);
public sealed record Revision(Guid Id, Guid ProjectId, Guid IdeaId, string Name, string Body)
{
    public string? DiscoveryJson { get; init; }
    public int Number { get; init; } = 1;
    public Guid? ParentId { get; init; }
    public string? Answers { get; init; }
    public DateTimeOffset CreatedUtc { get; init; } = DateTimeOffset.UtcNow;
}
public sealed record Analysis(Guid Id, Guid OwnerId, Guid ProjectId, string Operation, string InputJson, Guid RevisionId, Guid RequestKey, string Provider,
    bool TeamEnabled, DateTimeOffset CreatedUtc, string Status)
{
    public Guid? LeaseToken { get; init; }
    public long? LeaseUntilMs { get; init; }
    public int AttemptCount { get; init; }
    public string? Reason { get; init; }
    public long EnqueuedMs { get; init; } = CreatedUtc.ToUnixTimeMilliseconds();
}

public sealed record Attempt(Guid ExecutionId, int Number, string Stage, DateTimeOffset StartedUtc)
{
    public string? Verdict { get; init; }
    public string? Response { get; init; }
    public string? ValidationErrors { get; init; }
}

public sealed record Artifact(Guid Id, Guid? ExecutionId, Guid RevisionId, string Markdown,
    string Origin, string DeclaredProvider, string Verdict, string Approval, DateTimeOffset CreatedUtc)
{
    public Guid? ImportProjectId { get; init; }
    public Guid? ImportKey { get; init; }
}
