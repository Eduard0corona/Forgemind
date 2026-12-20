CREATE TABLE [Projects] (
    [Id] uniqueidentifier NOT NULL,
    [OwnerId] uniqueidentifier NOT NULL,
    [Name] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_Projects] PRIMARY KEY ([Id]),
    CONSTRAINT [AK_Projects_OwnerId_Id] UNIQUE ([OwnerId], [Id])
);
GO


CREATE TABLE [Ideas] (
    [Id] uniqueidentifier NOT NULL,
    [ProjectId] uniqueidentifier NOT NULL,
    CONSTRAINT [PK_Ideas] PRIMARY KEY ([Id]),
    CONSTRAINT [AK_Ideas_ProjectId_Id] UNIQUE ([ProjectId], [Id]),
    CONSTRAINT [FK_Ideas_Projects_ProjectId] FOREIGN KEY ([ProjectId]) REFERENCES [Projects] ([Id]) ON DELETE CASCADE
);
GO


CREATE TABLE [Revisions] (
    [Id] uniqueidentifier NOT NULL,
    [ProjectId] uniqueidentifier NOT NULL,
    [IdeaId] uniqueidentifier NOT NULL,
    [Name] nvarchar(max) NOT NULL,
    [Body] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_Revisions] PRIMARY KEY ([Id]),
    CONSTRAINT [AK_Revisions_ProjectId_Id] UNIQUE ([ProjectId], [Id]),
    CONSTRAINT [FK_Revisions_Ideas_ProjectId_IdeaId] FOREIGN KEY ([ProjectId], [IdeaId]) REFERENCES [Ideas] ([ProjectId], [Id]) ON DELETE CASCADE
);
GO


CREATE TABLE [Executions] (
    [Id] uniqueidentifier NOT NULL,
    [OwnerId] uniqueidentifier NOT NULL,
    [ProjectId] uniqueidentifier NOT NULL,
    [Operation] nvarchar(64) NOT NULL,
    [InputJson] nvarchar(max) NOT NULL,
    [RevisionId] uniqueidentifier NOT NULL,
    [RequestKey] uniqueidentifier NOT NULL,
    [Provider] nvarchar(max) NOT NULL,
    [TeamEnabled] bit NOT NULL,
    [CreatedUtc] datetimeoffset NOT NULL,
    [Status] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_Executions] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_Executions_Projects_OwnerId_ProjectId] FOREIGN KEY ([OwnerId], [ProjectId]) REFERENCES [Projects] ([OwnerId], [Id]),
    CONSTRAINT [FK_Executions_Revisions_ProjectId_RevisionId] FOREIGN KEY ([ProjectId], [RevisionId]) REFERENCES [Revisions] ([ProjectId], [Id]) ON DELETE CASCADE
);
GO


CREATE UNIQUE INDEX [IX_Executions_OwnerId_ProjectId_Operation_RequestKey] ON [Executions] ([OwnerId], [ProjectId], [Operation], [RequestKey]);
GO


CREATE INDEX [IX_Executions_ProjectId_RevisionId] ON [Executions] ([ProjectId], [RevisionId]);
GO


CREATE INDEX [IX_Revisions_ProjectId_IdeaId] ON [Revisions] ([ProjectId], [IdeaId]);
GO
