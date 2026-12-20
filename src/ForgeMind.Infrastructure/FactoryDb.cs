using ForgeMind.Domain;
using Microsoft.EntityFrameworkCore;

namespace ForgeMind.Infrastructure;

public sealed class FactoryDb(DbContextOptions<FactoryDb> options) : DbContext(options)
{
    public DbSet<Project> Projects => Set<Project>();
    public DbSet<Idea> Ideas => Set<Idea>();
    public DbSet<Revision> Revisions => Set<Revision>();
    public DbSet<Analysis> Executions => Set<Analysis>();

    protected override void OnModelCreating(ModelBuilder model)
    {
        model.Entity<Idea>().HasOne<Project>().WithMany().HasForeignKey(i => i.ProjectId);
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
