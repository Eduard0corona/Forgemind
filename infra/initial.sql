CREATE TABLE [Projects] (
    [Id] uniqueidentifier NOT NULL,
    [Name] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_Projects] PRIMARY KEY ([Id])
);
GO


CREATE TABLE [Ideas] (
    [Id] uniqueidentifier NOT NULL,
    [ProjectId] uniqueidentifier NOT NULL,
    CONSTRAINT [PK_Ideas] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_Ideas_Projects_ProjectId] FOREIGN KEY ([ProjectId]) REFERENCES [Projects] ([Id]) ON DELETE CASCADE
);
GO


CREATE TABLE [Revisions] (
    [Id] uniqueidentifier NOT NULL,
    [IdeaId] uniqueidentifier NOT NULL,
    [Name] nvarchar(max) NOT NULL,
    [Body] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_Revisions] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_Revisions_Ideas_IdeaId] FOREIGN KEY ([IdeaId]) REFERENCES [Ideas] ([Id]) ON DELETE CASCADE
);
GO


CREATE TABLE [Executions] (
    [Id] uniqueidentifier NOT NULL,
    [RevisionId] uniqueidentifier NOT NULL,
    [RequestKey] uniqueidentifier NOT NULL,
    [Provider] nvarchar(max) NOT NULL,
    [TeamEnabled] bit NOT NULL,
    [CreatedUtc] datetimeoffset NOT NULL,
    [Status] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_Executions] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_Executions_Revisions_RevisionId] FOREIGN KEY ([RevisionId]) REFERENCES [Revisions] ([Id]) ON DELETE CASCADE
);
GO


CREATE UNIQUE INDEX [IX_Executions_RevisionId_RequestKey] ON [Executions] ([RevisionId], [RequestKey]);
GO


CREATE INDEX [IX_Ideas_ProjectId] ON [Ideas] ([ProjectId]);
GO


CREATE INDEX [IX_Revisions_IdeaId] ON [Revisions] ([IdeaId]);
GO


