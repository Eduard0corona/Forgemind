namespace ForgeMind.Application;

public sealed class MockProvider : ISimulationProvider
{
    public Task<string> AnalyzeAsync(SimulationInput input, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        // A03 only exercises the pipeline. Treat user input as literal text.
        static string Quote(string value) => string.Join("\n", value.ReplaceLineEndings("\n").Split('\n').Select(s => "    " + s));
        return Task.FromResult($"""
            ## Idea recibida
            {Quote(input.Name)}

            {Quote(input.Idea)}

            ## Simulación técnica
            Equipo virtual activo = {input.TeamEnabled}
            Este borrador verifica el procesamiento y la recuperación. Falta el análisis de producto.
            """);
    }
}
