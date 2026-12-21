using ForgeMind.Application;
using Xunit;

namespace ForgeMind.Tests;

public class MarkdownValidatorTests
{
    const string Valid = """
        ## Problema y usuario
        Usuario
        ## Supuestos y evidencia
        Hipótesis
        ## Puntos ciegos
        Riesgo
        ## Oportunidades
        Piloto
        ## Viabilidad
        VALIDATE_FIRST
        ## MVP y exclusiones
        Alcance
        ## Roadmap
        Plan
        ## Preguntas abiertas
        Pregunta
        ## SPEC-001
        Historia
        ## Criterios de aceptación
        - AC-001 Dado un caso Cuando termina Entonces guarda
        - AC-002 Dado un error Cuando falla Entonces avisa
        ## Revisión crítica
        Alternativa
        """;

    [Theory]
    [InlineData("## Roadmap", "", "Roadmap")]
    [InlineData("## Roadmap", "## Roadmap\nA\n## Roadmap", "Roadmap")]
    [InlineData("## Roadmap", "## ", "Roadmap")]
    [InlineData("Plan", "   ", "Roadmap")]
    [InlineData("Plan", "### Solo subtítulo", "Roadmap")]
    [InlineData("## Roadmap", "    ## Roadmap", "Roadmap")]
    [InlineData("## Roadmap", "```md\n## Roadmap\n```", "Roadmap")]
    [InlineData("## Roadmap", "~~~~\n## Roadmap\n~~~\n~~~~", "Roadmap")]
    [InlineData("## Roadmap", "## Roadmap\nPlan\n## Extra", "EXTRA")]
    [InlineData("AC-002", "AC-001", "Criterios de aceptación")]
    [InlineData("AC-002", "AC-00X", "Criterios de aceptación")]
    [InlineData("- AC-002", "    - AC-002", "Criterios de aceptación")]
    [InlineData("Alternativa", "Alternativa\n```", "FENCE")]
    public void InvalidStructureReportsAffectedSection(string from, string to, string expected)
    {
        var result = MarkdownValidator.Validate(Valid.ReplaceLineEndings("\n").Replace(from, to));
        Assert.Contains(expected, result);
    }

    [Fact]
    public void ReversedHeadingsReportBothSections()
    {
        var result = MarkdownValidator.Validate(Valid.Replace("## Roadmap", "## TEMP")
            .Replace("## Viabilidad", "## Roadmap").Replace("## TEMP", "## Viabilidad"));
        Assert.Contains("Roadmap", result);
        Assert.Contains("Viabilidad", result);
    }

    [Fact]
    public void CodeExamplesAreNotSectionsOrCriteria()
    {
        var md = Valid.Replace("Plan", "Plan\n   ~~~md\n## Roadmap\n   ~~~~")
            .Replace("Entonces avisa", "Entonces avisa\n````md\n```\n- AC-001 Ejemplo\n````");
        Assert.Null(MarkdownValidator.Validate(md.ReplaceLineEndings("\r\n")));
    }
}
