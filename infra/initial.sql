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
    [DiscoveryJson] nvarchar(max) NULL,
    [Number] int NOT NULL,
    [ParentId] uniqueidentifier NULL,
    [Answers] nvarchar(max) NULL,
    [CreatedUtc] datetimeoffset NOT NULL,
    CONSTRAINT [AK_Revisions_IdeaId_Id] UNIQUE ([IdeaId], [Id]),
    CONSTRAINT [FK_Revisions_Revisions_IdeaId_ParentId] FOREIGN KEY ([IdeaId], [ParentId]) REFERENCES [Revisions] ([IdeaId], [Id]),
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
    [Status] nvarchar(32) NOT NULL,
    [LeaseToken] uniqueidentifier NULL,
    [LeaseUntilMs] bigint NULL,
    [AttemptCount] int NOT NULL,
    [Reason] nvarchar(max) NULL,
    [EnqueuedMs] bigint NOT NULL,
    CONSTRAINT [PK_Executions] PRIMARY KEY ([Id]),
    CONSTRAINT [AK_Executions_Id_RevisionId] UNIQUE ([Id], [RevisionId]),
    CONSTRAINT [FK_Executions_Projects_OwnerId_ProjectId] FOREIGN KEY ([OwnerId], [ProjectId]) REFERENCES [Projects] ([OwnerId], [Id]),
    CONSTRAINT [FK_Executions_Revisions_ProjectId_RevisionId] FOREIGN KEY ([ProjectId], [RevisionId]) REFERENCES [Revisions] ([ProjectId], [Id]) ON DELETE CASCADE
);
GO


CREATE TABLE [Artifacts] (
    [Id] uniqueidentifier NOT NULL,
    [ExecutionId] uniqueidentifier NULL,
    [ImportProjectId] uniqueidentifier NULL,
    [ImportKey] uniqueidentifier NULL,
    [RevisionId] uniqueidentifier NOT NULL,
    [Markdown] nvarchar(max) NOT NULL,
    [Origin] nvarchar(max) NOT NULL,
    [DeclaredProvider] nvarchar(max) NOT NULL,
    [Verdict] nvarchar(max) NOT NULL,
    [Approval] nvarchar(max) NOT NULL,
    [CreatedUtc] datetimeoffset NOT NULL,
    CONSTRAINT [PK_Artifacts] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_Artifacts_Revisions_ImportProjectId_RevisionId] FOREIGN KEY ([ImportProjectId], [RevisionId]) REFERENCES [Revisions] ([ProjectId], [Id]),
    CONSTRAINT [FK_Artifacts_Revisions_RevisionId] FOREIGN KEY ([RevisionId]) REFERENCES [Revisions] ([Id]),
    CONSTRAINT [FK_Artifacts_Executions_ExecutionId_RevisionId] FOREIGN KEY ([ExecutionId], [RevisionId]) REFERENCES [Executions] ([Id], [RevisionId]) ON DELETE CASCADE
);
GO


CREATE TABLE [Attempts] (
    [ExecutionId] uniqueidentifier NOT NULL,
    [Number] int NOT NULL,
    [Stage] nvarchar(max) NOT NULL,
    [StartedUtc] datetimeoffset NOT NULL,
    [Verdict] nvarchar(max) NULL,
    [Response] nvarchar(max) NULL,
    [ValidationErrors] nvarchar(max) NULL,
    CONSTRAINT [PK_Attempts] PRIMARY KEY ([ExecutionId], [Number]),
    CONSTRAINT [FK_Attempts_Executions_ExecutionId] FOREIGN KEY ([ExecutionId]) REFERENCES [Executions] ([Id]) ON DELETE CASCADE
);
GO


CREATE UNIQUE INDEX [IX_Artifacts_ExecutionId] ON [Artifacts] ([ExecutionId]) WHERE [ExecutionId] IS NOT NULL;
GO

CREATE UNIQUE INDEX [IX_Artifacts_ImportProjectId_ImportKey] ON [Artifacts] ([ImportProjectId], [ImportKey]) WHERE [ImportKey] IS NOT NULL;
GO

CREATE INDEX [IX_Artifacts_ImportProjectId_RevisionId] ON [Artifacts] ([ImportProjectId], [RevisionId]);
GO

CREATE INDEX [IX_Artifacts_RevisionId] ON [Artifacts] ([RevisionId]);
GO

CREATE UNIQUE INDEX [IX_Revisions_IdeaId_Number] ON [Revisions] ([IdeaId], [Number]);
GO

CREATE INDEX [IX_Revisions_IdeaId_ParentId] ON [Revisions] ([IdeaId], [ParentId]);
GO


CREATE INDEX [IX_Artifacts_ExecutionId_RevisionId] ON [Artifacts] ([ExecutionId], [RevisionId]);
GO


CREATE UNIQUE INDEX [IX_Executions_OwnerId_ProjectId_Operation_RequestKey] ON [Executions] ([OwnerId], [ProjectId], [Operation], [RequestKey]);
GO


CREATE INDEX [IX_Executions_ProjectId_RevisionId] ON [Executions] ([ProjectId], [RevisionId]);
GO


CREATE INDEX [IX_Executions_Status_EnqueuedMs] ON [Executions] ([Status], [EnqueuedMs]);
GO


CREATE INDEX [IX_Revisions_ProjectId_IdeaId] ON [Revisions] ([ProjectId], [IdeaId]);
GO
