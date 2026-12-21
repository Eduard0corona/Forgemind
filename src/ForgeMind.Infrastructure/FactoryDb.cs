using ForgeMind.Domain;
using Microsoft.EntityFrameworkCore;

namespace ForgeMind.Infrastructure;

public sealed class FactoryDb(DbContextOptions<FactoryDb> options) : DbContext(options)
{
    public DbSet<Project> Projects => Set<Project>();
    public DbSet<Idea> Ideas => Set<Idea>();
    public DbSet<Revision> Revisions => Set<Revision>();
    public DbSet<Analysis> Executions => Set<Analysis>();

    public DbSet<Attempt> Attempts => Set<Attempt>();
    public DbSet<Artifact> Artifacts => Set<Artifact>();

    protected override void OnModelCreating(ModelBuilder model)
    {
        model.Entity<Analysis>().Property(x => x.Status).HasMaxLength(32);
        model.Entity<Analysis>().HasIndex(x => new { x.Status, x.EnqueuedMs });
        model.Entity<Attempt>().HasKey(x => new { x.ExecutionId, x.Number });
        model.Entity<Attempt>().HasOne<Analysis>().WithMany().HasForeignKey(x => x.ExecutionId);
        model.Entity<Artifact>().HasIndex(a => new { a.ImportProjectId, a.ImportKey })
            .IsUnique().HasFilter("[ImportKey] IS NOT NULL");
        model.Entity<Artifact>().HasOne<Revision>().WithMany()
            .HasForeignKey(a => new { a.ImportProjectId, a.RevisionId })
            .HasPrincipalKey(r => new { r.ProjectId, r.Id }).OnDelete(DeleteBehavior.NoAction);
        model.Entity<Artifact>().HasIndex(x => x.ExecutionId).IsUnique().HasFilter("[ExecutionId] IS NOT NULL");
        model.Entity<Artifact>().HasOne<Revision>().WithMany().HasForeignKey(a => a.RevisionId)
            .OnDelete(DeleteBehavior.NoAction);
        model.Entity<Artifact>().HasOne<Analysis>().WithMany()
            .HasForeignKey(x => new { x.ExecutionId, x.RevisionId })
            .HasPrincipalKey(x => new { x.Id, x.RevisionId }).OnDelete(DeleteBehavior.Cascade);
        model.Entity<Idea>().HasOne<Project>().WithMany().HasForeignKey(i => i.ProjectId);
        model.Entity<Revision>().HasIndex(r => new { r.IdeaId, r.Number }).IsUnique();
        model.Entity<Revision>().HasOne<Revision>().WithMany()
            .HasForeignKey(r => new { r.IdeaId, r.ParentId })
            .HasPrincipalKey(r => new { r.IdeaId, r.Id }).OnDelete(DeleteBehavior.NoAction);
        model.Entity<Revision>().HasOne<Idea>().WithMany()
            .HasForeignKey(r => new { r.ProjectId, r.IdeaId })
            .HasPrincipalKey(i => new { i.ProjectId, i.Id });
        model.Entity<Analysis>().HasOne<Revision>().WithMany()
            .HasForeignKey(e => new { e.ProjectId, e.RevisionId })
            .HasPrincipalKey(r => new { r.ProjectId, r.Id });
        model.Entity<Analysis>().HasOne<Project>().WithMany()
            .HasForeignKey(e => new { e.OwnerId, e.ProjectId })
            .HasPrincipalKey(p => new { p.OwnerId, p.Id })
            .OnDelete(DeleteBehavior.NoAction);
        model.Entity<Analysis>().Property(e => e.Operation).HasMaxLength(64);
        model.Entity<Analysis>().HasIndex(e => new { e.OwnerId, e.ProjectId, e.Operation, e.RequestKey }).IsUnique();
    }
}
