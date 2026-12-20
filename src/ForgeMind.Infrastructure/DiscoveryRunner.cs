using ForgeMind.Application;

namespace ForgeMind.Infrastructure;

public sealed class DiscoveryRunner(FactoryDb db, ISimulationProvider provider, TimeProvider clock)
{
    public Task<bool> StepAsync(CancellationToken ct = default) => Task.FromResult(false);
}
