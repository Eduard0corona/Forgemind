using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using ForgeMind.Application;
using ForgeMind.Infrastructure;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace ForgeMind.Tests;

public sealed partial class DiscoveryTests
{
    static async Task ProcessStep(IServiceProvider services)
    {
        using var scope = services.CreateScope();
        var runner = new DiscoveryRunner(scope.ServiceProvider.GetRequiredService<FactoryDb>(),
            new MockProvider(), TimeProvider.System);
        Assert.True(await runner.StepAsync());
    }

    async Task<string> Discover(string idea, object? discovery, bool teamEnabled, string verdict)
    {
        Uri location;
        Guid revisionId;
        using (var host = Host())
        using (var client = Client(host))
        {
            var project = await Project(client);
            var created = await client.PostAsJsonAsync($"/api/projects/{project}/ideas",
                new { name = "Piloto", idea, discovery });
            Assert.Equal(HttpStatusCode.Created, created.StatusCode);
            var ids = await created.Content.ReadFromJsonAsync<JsonElement>();
            revisionId = ids.GetProperty("revisionId").GetGuid();
            client.DefaultRequestHeaders.Add("Idempotency-Key", Guid.NewGuid().ToString());
            var response = await client.PostAsJsonAsync($"{created.Headers.Location}/analyses",
                new { revisionId, provider = "Mock", teamEnabled });
            Assert.Equal(HttpStatusCode.Accepted, response.StatusCode);
            location = response.Headers.Location!;
            await ProcessStep(host.Services);
        }

        // Use a new process scope for validation. Never regenerate the verdict.
        using var restarted = Host();
        using var reader = Client(restarted);
        await ProcessStep(restarted.Services);
        var state = await reader.GetFromJsonAsync<JsonElement>(location);
        Assert.Equal("COMPLETED", state.GetProperty("status").GetString());
        using var scope = restarted.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<FactoryDb>();
        var artifact = Assert.Single(db.Artifacts);
        Assert.Equal(verdict, artifact.Verdict);
        Assert.Equal(verdict, state.GetProperty("verdict").GetString());
        Assert.Equal("DRAFT", artifact.Approval);
        Assert.Equal("SIMULATED", artifact.Origin);
        Assert.Equal(revisionId, artifact.RevisionId);
        Assert.Single(db.Attempts);
        var md = await reader.GetStringAsync($"/api/artifacts/{artifact.Id}");
        Assert.Contains(verdict, md);
        Assert.Equal(11, md.Split('\n').Count(l => l.StartsWith("## ")));
        return md;
    }

    [Fact]
    public async Task AmbiguousIdeaSeparatesAssumptionsAndUnverifiedFigures()
    {
        var md = await Discover("Quiero vender más", new { unverifiedClaim = "Ahorro del 75%" }, false, "VALIDATE_FIRST");
        const string assumption = "el primer cliente podría ser quien realiza la tarea manualmente";
        Assert.Contains("Supuesto por validar · " + assumption, Section(md, "Supuestos y evidencia"));
        Assert.DoesNotContain(assumption, Section(md, "Problema y usuario"), StringComparison.OrdinalIgnoreCase);
        Assert.Contains("75%", md.Split("Evidencia pendiente").Last());
        Assert.DoesNotContain("75%", md.Split("Evidencia pendiente").First());
        Assert.Contains("## Puntos ciegos", md);
        Assert.Contains("Alternativa más simple", md);
        Assert.DoesNotContain("### Arquitectura", md);
    }

    [Fact]
    public async Task ApprovedAzureWinsOverIncompatibleProposal()
    {
        var md = await Discover("Registrar proveedores", new { requiredCloud = "Azure", proposedCloud = "AWS" },
            true, "VALIDATE_FIRST");
        var evidence = Section(md, "Supuestos y evidencia");
        Assert.Contains("Decisión vigente sobre la nube\n\n    Azure\n", evidence);
        Assert.Contains("Alternativa propuesta, pendiente de aprobación\n\n    AWS\n", evidence);
        Assert.Contains("Impacto", md);
        foreach (var role in new[] { "Producto", "Arquitectura", "QA", "Desacuerdo" })
            Assert.Contains("### " + role, md);
    }

    static string Section(string md, string title)
    {
        var sections = md.Split("## " + title + "\n\n");
        Assert.Equal(2, sections.Length);
        return sections[1].Split("\n## ")[0];
    }

    [Theory]
    [InlineData(12750, null, "Presupuesto mensual declarado de 12750 MXN", "¿Cuál es el costo mínimo mensual en MXN?")]
    [InlineData(null, 7350, "Costo mínimo mensual declarado de 7350 MXN", "¿Cuál es el presupuesto mensual en MXN?")]
    [InlineData(0, null, "Presupuesto mensual declarado de 0 MXN", "¿Cuál es el costo mínimo mensual en MXN?")]
    public async Task PartialFinancesPreserveKnownAmountAndAskForMissingValue(
        int? monthlyBudgetMxn, int? minimumMonthlyCostMxn, string known, string question)
    {
        var md = await Discover("Pedidos", new { monthlyBudgetMxn, minimumMonthlyCostMxn },
            false, "VALIDATE_FIRST");
        var viability = Section(md, "Viabilidad");
        Assert.Contains(known, viability);
        Assert.DoesNotContain("frente al presupuesto", viability);
        Assert.Contains(question, Section(md, "Preguntas abiertas"));
    }

    [Fact]
    public async Task UnaffordableMinimumCompletesWithNoGo()
    {
        var md = await Discover("Automatizar pedidos", new { monthlyBudgetMxn = 0, minimumMonthlyCostMxn = 350 },
            false, "NO_GO");
        Assert.Contains("350", md);
        Assert.Contains("MXN", md);
        Assert.Contains("presupuesto", md);
    }

    [Fact]
    public async Task DefinedIdeaAtBudgetBoundarySupportsPilot()
    {
        var md = await Discover("Registrar proveedores\n## Otro título", new {
            actor = "Comprador", action = "registrar proveedor", successMetric = "Alta en dos minutos",
            requiredCloud = "Azure", proposedCloud = "azure", monthlyBudgetMxn = 350, minimumMonthlyCostMxn = 350
        }, false, "GO_WITH_CONDITIONS");
        Assert.Contains("Comprador", md);
        Assert.Contains("Alta en dos minutos", md);
        Assert.Contains("AC-001 Dado", md);
        Assert.Contains("AC-002 Dado", md);
        Assert.DoesNotContain("### Desacuerdo", md);
    }

    [Fact]
    public async Task NegativeCostsAreRejectedBeforeSaving()
    {
        using var host = Host();
        using var client = Client(host);
        var project = await Project(client);
        var response = await client.PostAsJsonAsync($"/api/projects/{project}/ideas",
            new { name = "Test", idea = "Pedidos", discovery = new { minimumMonthlyCostMxn = -1 } });
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        using var scope = host.Services.CreateScope();
        Assert.Empty(scope.ServiceProvider.GetRequiredService<FactoryDb>().Revisions);
    }

    [Fact]
    public async Task TeamSwitchChangesPerspectivesWithoutChangingVerdictOrDecision()
    {
        var input = new SimulationInput("Piloto", "Registrar proveedores", "discovery-v2", [], 2, false,
            new DiscoveryBrief("Comprador", "Alta", "Dos minutos", "Azure", "AWS"));
        var mock = new MockProvider();
        var solo = await mock.AnalyzeAsync(input, default);
        var team = await mock.AnalyzeAsync(input with { TeamEnabled = true }, default);
        Assert.Equal("VALIDATE_FIRST", solo.Verdict);
        Assert.Equal(solo.Verdict, team.Verdict);
        Assert.StartsWith(solo.Markdown, team.Markdown);
        Assert.DoesNotContain("### Desacuerdo", solo.Markdown);
        Assert.Contains("### Desacuerdo", team.Markdown);
        Assert.Contains("Alternativa más simple", solo.Markdown);
    }
}
