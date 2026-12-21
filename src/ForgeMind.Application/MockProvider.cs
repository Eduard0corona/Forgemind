using System.Globalization;
using System.Text;

namespace ForgeMind.Application;

// Deterministic contract simulator. No web lookup, external model or inferred business facts.
public sealed class MockProvider : ISimulationProvider
{
    static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
    static string Money(decimal n) => n.ToString(CultureInfo.InvariantCulture) + " MXN";

    public Task<SimulationResult> AnalyzeAsync(SimulationInput input, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var brief = input.Discovery ?? new DiscoveryBrief();
        var actor = Clean(brief.Actor);
        var action = Clean(brief.Action);
        var metric = Clean(brief.SuccessMetric);
        var required = Clean(brief.RequiredCloud);
        var proposed = Clean(brief.ProposedCloud);
        var claim = Clean(brief.UnverifiedClaim);
        var conflict = required != null && proposed != null &&
            !string.Equals(required, proposed, StringComparison.OrdinalIgnoreCase);
        var unaffordable = brief.MinimumMonthlyCostMxn > brief.MonthlyBudgetMxn;
        var incomplete = actor == null || action == null || metric == null;
        var verdict = unaffordable ? "NO_GO"
            : conflict || incomplete ? "VALIDATE_FIRST" : "GO_WITH_CONDITIONS";

        var md = new StringBuilder();
        void Section(string title) => md.Append("## ").Append(title).Append("\n\n");
        void Line(string text) => md.Append(text).Append("\n\n");
        // Render submitted text as literal blocks, including embedded Markdown headings.
        void Literal(string text)
        {
            foreach (var line in text.ReplaceLineEndings("\n").Split('\n'))
                md.Append("    ").Append(line).Append('\n');
            md.Append('\n');
        }

        Section("Problema y usuario");
        Line("Idea declarada por el usuario");
        Literal(input.Name + "\n" + input.Idea);
        if (Clean(input.Answers) is { } answers)
        {
            Line("Respuestas del usuario");
            Literal(answers);
        }
        if (actor != null) { Line("Usuario definido"); Literal(actor); }
        else Line("El perfil del usuario está pendiente de confirmar.");

        Section("Supuestos y evidencia");
        Line(actor == null
            ? "Supuesto por validar · el primer cliente podría ser quien realiza la tarea manualmente."
            : "Supuesto por validar · el usuario declarado puede completar un piloto real.");
        if (required != null) { Line("Decisión vigente sobre la nube"); Literal(required); }
        if (proposed != null) { Line("Alternativa propuesta, pendiente de aprobación"); Literal(proposed); }
        if (claim != null) { Line("Evidencia pendiente · afirmación sin fuente verificada"); Literal(claim); }
        Line("Simulación basada solo en los datos declarados. Sin investigación externa.");

        Section("Puntos ciegos");
        if (conflict) Line("Conflicto de nube. Impacto en despliegue, identidad y costos. Conservar la decisión vigente.");
        if (metric == null) Line("Sin indicador de éxito, el piloto podría terminar sin una conclusión.");
        if (brief.MinimumMonthlyCostMxn == null || brief.MonthlyBudgetMxn == null)
            Line("Faltan datos para comparar el costo mínimo con el presupuesto mensual.");
        Line("Falta medir cuánto trabajo manual genera corregir una captura incompleta.");

        Section("Oportunidades");
        Line("Registrar los motivos de rechazo en el piloto y priorizar la corrección que más retrabajo evite.");

        Section("Viabilidad");
        Line(verdict);
        if (brief.MinimumMonthlyCostMxn is decimal cost && brief.MonthlyBudgetMxn is decimal budget)
            Line($"Costo mínimo mensual declarado de {Money(cost)} frente al presupuesto de {Money(budget)}.");
        else if (brief.MonthlyBudgetMxn is decimal knownBudget)
            Line($"Presupuesto mensual declarado de {Money(knownBudget)}.");
        else if (brief.MinimumMonthlyCostMxn is decimal knownCost)
            Line($"Costo mínimo mensual declarado de {Money(knownCost)}.");
        Line(verdict switch
        {
            "NO_GO" => "El costo mínimo supera el presupuesto. Reducir el alcance o revisar el límite antes de invertir.",
            "VALIDATE_FIRST" => "Resolver la información faltante o el conflicto antes de planificar.",
            _ => "Probar un flujo con el usuario y contrastar la métrica con la línea base antes de ampliar."
        });

        Section("MVP y exclusiones");
        Line("Piloto propuesto de una sola tarea. Dejar integraciones y automatización masiva fuera del piloto.");
        if (action != null) Literal(action);
        if (metric != null) { Line("Indicador propuesto"); Literal(metric); }

        Section("Roadmap");
        Line("1. Resolver restricciones y registrar la línea base.\n2. Tras la aprobación, ejecutar el piloto.\n3. Comparar resultados y decidir si se amplía.");

        Section("Preguntas abiertas");
        if (brief.MonthlyBudgetMxn != null && brief.MinimumMonthlyCostMxn == null)
            Line("¿Cuál es el costo mínimo mensual en MXN?");
        if (brief.MinimumMonthlyCostMxn != null && brief.MonthlyBudgetMxn == null)
            Line("¿Cuál es el presupuesto mensual en MXN?");
        if (actor == null) Line("¿Quién ejecutará la tarea en el primer piloto?");
        if (action == null) Line("¿Qué tarea concreta debe terminar esa persona?");
        if (metric == null) Line("¿Qué resultado medible justificaría continuar?");
        if (conflict) Line("¿Se descarta la nube propuesta o se solicita revisar la decisión vigente?");
        if (unaffordable) Line("¿Qué parte del alcance puede reducir el costo mínimo?");
        if (!conflict && !unaffordable && !incomplete) Line("¿Cuál es el valor actual del indicador antes del piloto?");

        Section("SPEC-001");
        Line("Historia propuesta para revisión");
        Literal($"Como {actor ?? "[usuario pendiente]"} quiero {action ?? "[tarea pendiente]"} para evaluar {metric ?? "[indicador pendiente]"}.");
        Line("Con datos completos, registrar el resultado de la tarea. Ante datos faltantes, pedir corrección. Depende de habilitar un caso de prueba autorizado.");

        Section("Criterios de aceptación");
        Line("- AC-001 Dado un caso completo Cuando el usuario termina la tarea Entonces queda un resultado asociado al caso.\n- AC-002 Dado un caso incompleto Cuando intenta terminar la tarea Entonces se indican los campos pendientes sin registrar un éxito.");

        Section("Revisión crítica");
        Line("Alternativa más simple · ensayar primero con una plantilla manual. Si logra el mismo resultado con menor esfuerzo, aplazar el desarrollo.");
        if (input.TeamEnabled)
        {
            Line("### Producto\n\nValidar el beneficio con el primer usuario antes de ampliar.");
            Line("### Arquitectura\n\n" + (conflict
                ? "Mantener la nube aprobada y descartar el cambio sin autorización."
                : "Aislar el flujo sin añadir servicios hasta medir su necesidad."));
            Line("### QA\n\nRepetir un caso válido y uno incompleto. Verificar que el segundo no infle la métrica.");
            if (conflict) Line("### Desacuerdo\n\nLa propuesta de cambiar de nube contradice la decisión de arquitectura. La decisión original sigue vigente.");
        }
        return Task.FromResult(new SimulationResult(md.ToString(), verdict));
    }
}
