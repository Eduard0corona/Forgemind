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
        model.Entity<Revision>().HasOne<Idea>().WithMany().HasForeignKey(r => r.IdeaId);
        model.Entity<Analysis>().HasOne<Revision>().WithMany().HasForeignKey(e => e.RevisionId);
        model.Entity<Analysis>().HasIndex(e => new { e.RevisionId, e.RequestKey }).IsUnique();
    }
}
