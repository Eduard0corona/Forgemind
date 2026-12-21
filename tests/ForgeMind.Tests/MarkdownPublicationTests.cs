using ForgeMind.Infrastructure;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace ForgeMind.Tests;

public sealed partial class DiscoveryTests
{
    [Theory]
    [InlineData("hidden-heading", false)]
    [InlineData("nested-fence", false)]
    [InlineData("duplicate-setext", false)]
    [InlineData("hidden-criteria", false)]
    [InlineData("empty-comment", false)]
    [InlineData("visible-fence", true)]
    [InlineData("visible-indent", true)]
    public async Task MarkdownVisibilityControlsPublication(string sample, bool valid)
    {
        using var host = Host();
        using var client = Client(host);
        await Enqueue(client);
        var probe = new Probe();
        var clock = new Clock();
        Assert.True(await Step(host.Services, probe, clock));
        using var scope = host.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        var md = (await db.Attempts.AsNoTracking().SingleAsync()).Response!;
        var start = md.IndexOf("## Roadmap", StringComparison.Ordinal);
        var end = md.IndexOf("## Preguntas abiertas", StringComparison.Ordinal);
        var changed = sample switch {
            "nested-fence" => md[..start] + "- ~~~md\n  ## Roadmap\n  Plan\n    ~~~\n\n" + md[end..],
            "duplicate-setext" => md[..end] + "Roadmap\n-------\n\nPlan B\n\n" + md[end..],
            "hidden-heading" => md[..start] + "<!--\n" + md[start..end] + "-->\n\n" + md[end..],
            "hidden-criteria" => md.Replace("- AC-001", "<!--\n- AC-001").Replace("## Revisión crítica", "-->\n\n## Revisión crítica"),
            "empty-comment" => md[..start] + "## Roadmap\n\n<!-- pendiente -->\n\n" + md[end..],
            "visible-fence" => md[..start] + "## Roadmap\n\n```text\n1. Piloto\n2. Medición\n```\n\n" + md[end..],
            _ => md[..start] + "## Roadmap\n\n    1. Piloto\n    2. Medición\n\n" + md[end..]
        };
        Assert.NotEqual(md, changed);
        await db.Attempts.ExecuteUpdateAsync(s => s.SetProperty(a => a.Response, changed));
        Assert.True(await Step(host.Services, probe, clock));
        var job = await db.Executions.AsNoTracking().SingleAsync();
        Assert.Equal(valid ? "COMPLETED" : "RETRY_PENDING", job.Status);
        Assert.Equal(valid ? 1 : 0, await db.Artifacts.CountAsync());
    }
}
