# R1 de la fábrica (PLAN-003 §7). Lo llama .githooks/pre-push.
# Git pasa por stdin una línea por ref que va a actualizar: <ref local> <sha local> <ref remota> <sha remota>.
# Git ya resolvió HEAD, @, comillas, comodines, --all, --branches y --mirror, así que basta con mirar la ref
# remota. Sale con 1 para rechazar el push completo; cualquier error interno también.

$ErrorActionPreference = 'Stop'

try {
    foreach ($line in @([Console]::In.ReadToEnd() -split "`r?`n")) {
        if (-not $line.Trim()) { continue }
        $remoteRef = ($line -split '\s+')[2]
        if ($remoteRef -match '^refs/heads/(main|master)$') {
            [Console]::Error.WriteLine("Bloqueado por el hook pre-push (PLAN-003 §7): push a $remoteRef. Los cambios llegan a main por PR; si es intencional, lo hace el propietario.")
            exit 1
        }
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine("Bloqueado por el hook pre-push: error interno, se rechaza por seguridad: $($_.Exception.Message)")
    exit 1
}
