namespace ForgeMind.Domain;

public sealed record Project(Guid Id, string Name);
public sealed record Idea(Guid Id, Guid ProjectId);
public sealed record Revision(Guid Id, Guid IdeaId, string Name, string Body);
public sealed record Analysis(Guid Id, Guid RevisionId, Guid RequestKey, string Provider,
    bool TeamEnabled, DateTimeOffset CreatedUtc, string Status);
