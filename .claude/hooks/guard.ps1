# Guarda de la fábrica (PLAN-003 §7). Hook PreToolUse de Claude Code.
# Lee el evento en JSON por stdin. Sale con 2 y un motivo en stderr para bloquear; con 0 para permitir.
# Falla cerrado: cualquier error interno también sale con 2.
#
# Reglas siempre activas:
#   R1 push a main o master (refspec explícito, --all, --mirror o push sin refspec estando en main)
#   R2 archivos o contenido de secretos en git add o git commit
#   R3 gh pr merge --admin; escrituras por gh api a rulesets, protección de rama, statuses, check runs,
#      colaboradores o webhooks
# Regla activa solo en proyectos de la fábrica (.claude/fabrica.json con "proyectoFabrica": true):
#   R4 edición de rutas protegidas (PLAN-003 §5, condición 4)
#
# Es una segunda barrera: lee el texto del comando y no ve lo que lanza un script. La primera es GitHub.

$ErrorActionPreference = 'Stop'

function Get-Refspecs([string] $args_) {
    # Tokens que no son opciones; el primero es el remoto.
    $tokens = @($args_ -split '\s+' | ForEach-Object { $_.Trim('"', "'", ')', '`') } | Where-Object { $_ -and -not $_.StartsWith('-') })
    if ($tokens.Count -le 1) { return @() }
    return $tokens[1..($tokens.Count - 1)]
}

function Test-PushToMain([string] $command, [string] $dir) {
    foreach ($m in [regex]::Matches($command, $GitPrefix + 'push\b(?<rest>[^;&|\n]*)')) {
        $args_ = $m.Groups['rest'].Value.Trim()
        if ($args_ -match '(^|\s)--(all|mirror)(\s|$)') { return 'push con --all o --mirror' }
        $refspecs = @(Get-Refspecs $args_)
        $branch = (& git -C (Get-GitDir $m.Groups['opts'].Value $dir) rev-parse --abbrev-ref HEAD 2>$null)
        foreach ($r in $refspecs) {
            $target = ($r.TrimStart('+') -split ':')[-1]
            # HEAD o @ sin destino explícito empujan la rama actual.
            if ($target -in @('HEAD', '@')) { $target = $branch }
            if ($target -match '^(refs/heads/)?(main|master)$') { return "push a $target" }
        }
        if ($refspecs.Count -eq 0 -and $branch -in @('main', 'master')) { return "push sin refspec desde la rama $branch" }
    }
    return $null
}

$SecretNamePattern = '(^|/)\.env(\.(?!example$|sample$|template$)[^/]+)?$|\.dpapi$|\.pfx$|\.p12$|\.key$|(^|/)id_(rsa|ed25519|ecdsa|dsa)$|(^|/)credentials\.json$|(^|/)secrets?\.json$|\.publishsettings$'
$SecretContentPatterns = @(
    'sk-ant-[A-Za-z0-9_\-]{20,}',
    'gh[pousr]_[A-Za-z0-9]{30,}',
    'github_pat_[A-Za-z0-9_]{30,}',
    '-----BEGIN [A-Z ]*PRIVATE KEY-----',
    'AKIA[0-9A-Z]{16}',
    'AccountKey=[A-Za-z0-9+/=]{40,}'
)

function Test-SecretName([string] $path) {
    return ($path -replace '\\', '/') -match $SecretNamePattern
}

# Prefijo de un comando git, con opciones globales como -C <ruta>, -c k=v o --no-pager.
# Admite valores entre comillas (rutas con espacios, -c k="a b") y opciones cortas como -P.
$GitOptValue = '(?:"[^"]*"|''[^'']*''|[^\s"'']*(?:"[^"]*"|''[^'']*'')?[^\s"'']*)'
$GitPrefix = '\bgit\b(?<opts>(?:\s+(?:-[cC]\s+' + $GitOptValue + '|--(?:git-dir|work-tree|namespace)\s+' + $GitOptValue + '|--[\w-]+(?:=' + $GitOptValue + ')?|-[A-Za-z]))*)\s+'

function Get-GitDir([string] $opts, [string] $dir) {
    if ($opts -cmatch ('-C\s+(' + $GitOptValue + ')')) {
        $p = $Matches[1].Trim('"', "'")
        if ([IO.Path]::IsPathRooted($p)) { return $p }
        return (Join-Path $dir $p)
    }
    return $dir
}

function Test-Secrets([string] $command, [string] $dir) {
    foreach ($m in [regex]::Matches($command, $GitPrefix + 'add\b(?<rest>[^;&|\n]*)')) {
        foreach ($p in @($m.Groups['rest'].Value -split '\s+' | Where-Object { $_ -and -not $_.StartsWith('-') })) {
            if (Test-SecretName $p.Trim('"', "'")) { return "git add de un archivo de secretos: $p" }
        }
    }
    # Si el mismo comando hace git add, el índice todavía no refleja lo que se va a preparar: se revisa
    # también lo modificado y lo no rastreado (sin ignorados).
    $hasAdd = $command -match ($GitPrefix + 'add\b')
    foreach ($m in [regex]::Matches($command, $GitPrefix + 'commit\b(?<rest>[^;&|\n]*)')) {
        $d = Get-GitDir $m.Groups['opts'].Value $dir
        # --git-dir y --work-tree apuntan a otro repositorio que la guarda no resuelve: se bloquea.
        if ($m.Groups['opts'].Value -match '--(git-dir|work-tree)\b') { return 'commit con --git-dir o --work-tree, que la guarda no revisa' }
        # Se revisa siempre lo modificado y rastreado: commit -a o commit con rutas confirma el árbol de trabajo.
        $names = @(& git -C $d diff --cached --name-only 2>$null) + @(& git -C $d diff --name-only 2>$null)
        $diff = ((& git -C $d diff --cached -U0 2>$null) -join "`n") + "`n" + ((& git -C $d diff -U0 2>$null) -join "`n")
        if ($hasAdd) {
            foreach ($u in @(& git -C $d ls-files --others --exclude-standard 2>$null)) {
                if (-not $u) { continue }
                $names += $u
                $file = Join-Path $d $u
                if ((Test-Path -LiteralPath $file -PathType Leaf) -and (Get-Item -LiteralPath $file -Force).Length -le 1MB) {
                    $diff += "`n" + ((Get-Content -LiteralPath $file -Force -ErrorAction SilentlyContinue | ForEach-Object { "+$_" }) -join "`n")
                }
            }
        }
        foreach ($n in $names) { if ($n -and (Test-SecretName $n)) { return "commit con un archivo de secretos: $n" } }
        $added = ($diff -split "`n" | Where-Object { $_.StartsWith('+') -and -not $_.StartsWith('+++') }) -join "`n"
        foreach ($p in $SecretContentPatterns) {
            if ($added -cmatch $p) { return 'commit con contenido que parece un secreto (token o clave privada)' }
        }
    }
    return $null
}

function Test-RepoSettings([string] $command) {
    if ($command -match '\bgh\s+pr\s+merge\b[^;&|\n]*--admin') { return 'gh pr merge --admin' }
    if ($command -match '\bgh\s+api\s+graphql\b' -and $command -match '\bmutation\b' -and
        $command -match 'BranchProtectionRule|Ruleset|CheckRun|CheckSuite|Collaborator|Bypass') {
        return 'mutación de GraphQL sobre la configuración o los checks del repositorio'
    }
    foreach ($m in [regex]::Matches($command, '\bgh\s+api\b([^;&|\n]*)')) {
        $a = $m.Groups[1].Value
        # Incluye /git/refs (mover una rama, como main, sin push) y /contents/ de rutas protegidas.
        $sensitive = $a -match '/rulesets|/branches/\S+/protection|/statuses/|/check-runs|/check-suites|/collaborators|/hooks\b|/git/refs|/contents/(\.github/|\.claude/|CLAUDE\.md|\.mcp\.json|(docs/)?CODEOWNERS)'
        $write = $a -match '(-X|--method)(\s*|=)(POST|PUT|PATCH|DELETE)\b' -or $a -match '(^|\s)(-f|-F|--field|--raw-field|--input)(\s|=)'
        if ($sensitive -and $write) { return 'escritura por gh api a la configuración o a los checks del repositorio' }
    }
    return $null
}

$ProtectedPathPattern = '(^|/)\.github/workflows/|(^|/)\.claude/|(^|/)CLAUDE\.md$|(^|/)\.mcp\.json$|(^|/)CODEOWNERS$'
$ProtectedInCommandPattern = '\.github/workflows|\.claude/|\.claude\\|CLAUDE\.md|\.mcp\.json|CODEOWNERS'
$WriteIndicator = '>|\btee\b|\bsed\b[^;&|\n]*\s-i|\b(mv|cp|rm|truncate|touch|chmod|ln|dd|install|rsync)\b|\bgit\s+(rm|mv|checkout|restore|apply)\b|\b(python3?|perl|ruby|node|deno|pwsh|powershell)\b|Set-Content|Add-Content|Out-File|Remove-Item|Move-Item|Copy-Item|New-Item'

function Get-RepoRoot([string] $dir) {
    $root = (& git -C $dir rev-parse --show-toplevel 2>$null)
    if ($LASTEXITCODE -eq 0 -and $root) { return $root }
    return $dir
}

function Test-FactoryProject([string] $dir) {
    $marker = Join-Path (Get-RepoRoot $dir) '.claude/fabrica.json'
    if (-not (Test-Path $marker)) { return $false }
    return [bool]((Get-Content $marker -Raw | ConvertFrom-Json).proyectoFabrica)
}

function Get-RelativePath([string] $path, [string] $dir) {
    $p = $path -replace '\\', '/'
    $d = ($dir -replace '\\', '/').TrimEnd('/')
    if ($p.StartsWith("$d/", [StringComparison]::OrdinalIgnoreCase)) { return $p.Substring($d.Length + 1) }
    return $p
}

function Remove-HeredocBodies([string] $command) {
    # El cuerpo de un heredoc es texto solo cuando cat o tee lo escriben a un archivo y nada más en esa
    # línea lo consume (sin tubería, sustitución de comandos ni shell). En cualquier otro caso se revisa.
    # El cierre tiene que ser la etiqueta exacta (con tabuladores al inicio para <<-). Si no coincide, el
    # cuerpo no se quita y se revisa de más.
    # Solo con la etiqueta entre comillas: sin comillas, bash expande $(...) y `...` dentro del cuerpo.
    $pattern = '(?ms)^(?<head>[^\n]*<<-?\s*(?<q>[''"])(?<tag>[^\s''"<>|;&()\\]+)\k<q>[^\n]*)\n.*?^\t*\k<tag>$'
    return [regex]::Replace($command, $pattern, {
        param($m)
        $head = $m.Groups['head'].Value
        $plainWrite = $head -match '^\s*(cat\b[^|;&`$()]*>|tee\b)[^|;&`$()]*$'
        if ($plainWrite) { return $head }
        return $m.Value
    })
}

try {
    $event = [Console]::In.ReadToEnd() | ConvertFrom-Json
    # El directorio actual manda (sigue a Claude a un worktree o tras un cd); el del proyecto es el respaldo.
    $dir = if ($event.cwd) { $event.cwd } elseif ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { (Get-Location).Path }
    $tool = [string]$event.tool_name
    $reason = $null

    if ($tool -eq 'Bash' -or $tool -eq 'PowerShell') {
        # Une las continuaciones de línea antes de analizar.
        $command = Remove-HeredocBodies (([string]$event.tool_input.command) -replace '\\\r?\n', ' ')
        $reason = Test-PushToMain $command $dir
        if (-not $reason) { $reason = Test-Secrets $command $dir }
        if (-not $reason) { $reason = Test-RepoSettings $command }
        if (-not $reason -and (Test-FactoryProject $dir) -and $command -match $ProtectedInCommandPattern -and $command -match $WriteIndicator) {
            $reason = 'comando que escribe en una ruta protegida'
        }
    }
    elseif ($tool -in @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')) {
        $path = [string]$(if ($event.tool_input.file_path) { $event.tool_input.file_path } else { $event.tool_input.notebook_path })
        if ((Test-FactoryProject $dir) -and ((Get-RelativePath $path (Get-RepoRoot $dir)) -match $ProtectedPathPattern)) {
            $reason = "edición de una ruta protegida: $path"
        }
    }

    if ($reason) {
        [Console]::Error.WriteLine("Bloqueado por la guarda de la fábrica (PLAN-003 §7): $reason. Si es intencional, lo hace el propietario.")
        exit 2
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine("Guarda de la fábrica: error interno, se bloquea por seguridad: $($_.Exception.Message)")
    exit 2
}
