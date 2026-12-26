# R2 de la fábrica (PLAN-003 §7). Lo llama .githooks/pre-commit.
# Revisa lo que git va a confirmar: los nombres y las líneas agregadas del índice. Git ya resolvió git add,
# commit -a, commit con rutas (índice temporal en GIT_INDEX_FILE), -C, worktrees y alias, así que aquí no
# se interpreta ningún comando. Sale con 1 para rechazar el commit; cualquier error interno también.

$ErrorActionPreference = 'Stop'

$SecretNamePattern = '(^|/)\.env(\.(?!example$|sample$|template$)[^/]+)?$|\.dpapi$|\.pfx$|\.p12$|\.key$|(^|/)id_(rsa|ed25519|ecdsa|dsa)$|(^|/)credentials\.json$|(^|/)secrets?\.json$|\.publishsettings$'
$SecretContentPatterns = @(
    'sk-ant-[A-Za-z0-9_\-]{20,}',
    'gh[pousr]_[A-Za-z0-9]{30,}',
    'github_pat_[A-Za-z0-9_]{30,}',
    '-----BEGIN [A-Z ]*PRIVATE KEY-----',
    'AKIA[0-9A-Z]{16}',
    'AccountKey=[A-Za-z0-9+/=]{40,}'
)

function Block([string] $reason) {
    [Console]::Error.WriteLine("Bloqueado por el hook pre-commit (PLAN-003 §7): $reason. Si es intencional, lo hace el propietario.")
    exit 1
}

try {
    # -z evita que git ponga entre comillas las rutas con caracteres no ASCII (core.quotePath).
    $names = @(((& git diff --cached --name-only -z --diff-filter=ACMRT) -join '') -split "`0")
    if ($LASTEXITCODE -ne 0) { throw 'git diff --cached falló' }
    foreach ($n in $names) {
        if ($n -and (($n -replace '\\', '/') -match $SecretNamePattern)) { Block "commit con un archivo de secretos: $n" }
    }
    $diff = & git diff --cached -U0 --no-color --no-ext-diff --diff-filter=ACMRT
    if ($LASTEXITCODE -ne 0) { throw 'git diff --cached falló' }
    $added = ($diff | Where-Object { $_.StartsWith('+') -and -not $_.StartsWith('+++') }) -join "`n"
    foreach ($p in $SecretContentPatterns) {
        if ($added -cmatch $p) { Block 'commit con contenido que parece un secreto (token o clave privada)' }
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine("Bloqueado por el hook pre-commit: error interno, se rechaza por seguridad: $($_.Exception.Message)")
    exit 1
}
