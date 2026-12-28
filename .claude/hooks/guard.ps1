# Guarda de la fábrica (PLAN-003 §7). Hook PreToolUse de Claude Code.
# Lee el evento en JSON por stdin. Sale con 2 y un motivo en stderr para bloquear; con 0 para permitir.
# Falla cerrado: cualquier error interno también sale con 2.
#
# R1 (push a main) y R2 (secretos) los revisa git con los hooks de .githooks, que ven lo que de verdad se
# confirma o se empuja. Esta guarda cuida que esos hooks estén activos y que no se omitan:
#   RH commit o push con los hooks inactivos; --no-verify o commit -n; cambios a core.hooksPath;
#      configuración de git por variables de entorno
# Reglas siempre activas:
#   R3 gh pr merge --admin; escrituras por gh api a rulesets, protección de rama, statuses, check runs,
#      colaboradores, webhooks, refs, merges y contenido en main
# Regla activa solo en proyectos de la fábrica (.claude/fabrica.json con "proyectoFabrica": true):
#   R4 edición de rutas protegidas (PLAN-003 §5, condición 4). El proyecto se decide por el repositorio del
#      archivo destino, no por el directorio de la sesión: en Edit y Write, por la ruta del archivo; en un comando,
#      por el directorio de la sesión y por cada ruta de git -C, cd y las rutas absolutas del texto. Basta con que
#      una sea de la fábrica.
#
# Es una segunda barrera: lee el texto del comando y no ve lo que lanza un script. La primera es GitHub.

$ErrorActionPreference = 'Stop'
$HooksPathAllowed = '^\s*git\s+(-C\s+("[^"]*"|''[^'']*''|\S+)\s+)?config\s+(--local\s+)?(core\.hooksPath\s+\.githooks|(--get|--get-all)\s+core\.hooksPath)\s*$'

function Test-GitHooks([string] $command, [string] $dir) {
    # git acepta prefijos únicos de una opción larga: --no-veri, --no-verif.
    if ($command -match '--no-veri(f(y)?)?\b') { return 'omitir los hooks de git con --no-verify' }
    if ($command -cmatch '\bcommit\b[^;&|\n]*\s-(?!-)[abd-ln-zABDEG-Z]*n') { return 'omitir los hooks de git con commit -n' }
    # Cada comando que nombra core.hooksPath tiene que ser solo activarlo (.githooks) o leerlo (--get, --get-all).
    foreach ($segment in ($command -split '&&|\|\||[;|\n]')) {
        if ($segment -match 'core\.hookspath' -and $segment -notmatch $HooksPathAllowed) { return 'cambio a core.hooksPath' }
    }
    if ($command -cmatch '\bGIT_CONFIG_(PARAMETERS|COUNT|KEY_|VALUE_|GLOBAL|SYSTEM|NOSYSTEM)') { return 'configuración de git por variables de entorno' }
    if ($command -match '\bgit\b' -and $command -match '\b(commit|push)\b') {
        $root = Get-RepoRoot $dir
        $hasHooks = Test-Path (Join-Path $root '.githooks/pre-commit')
        if ($hasHooks -and (& git -C $root config --get core.hooksPath 2>$null) -ne '.githooks') {
            return 'commit o push con los hooks de git inactivos; actívalos con: git config core.hooksPath .githooks'
        }
    }
    return $null
}

function Test-RepoSettings([string] $command) {
    if ($command -match '\bgh\s+pr\s+merge\b[^;&|\n]*--admin') { return 'gh pr merge --admin' }
    if ($command -match '\bgh\s+repo\s+(edit|delete|rename|archive|unarchive)\b') { return 'cambio a la configuración del repositorio con gh repo' }
    if ($command -match '\bgh\s+(secret|variable)\s+(set|delete|remove)\b|\bgh\s+repo\s+deploy-key\s+(add|delete)\b|\bgh\s+workflow\s+(disable|enable)\b') {
        return 'cambio a secretos, variables, deploy keys o workflows del repositorio con gh'
    }
    if ($command -match '\bgh\s+api\s+graphql\b' -and $command -match '\bmutation\b' -and
        $command -match 'BranchProtectionRule|Ruleset|CheckRun|CheckSuite|Collaborator|Bypass|updateRepository|deleteRepository|archiveRepository') {
        return 'mutación de GraphQL sobre la configuración o los checks del repositorio'
    }
    foreach ($m in [regex]::Matches($command, '\bgh\s+api\b([^;&|\n]*)')) {
        $a = $m.Groups[1].Value
        # /git/refs y /merges mueven una rama (como main) sin PR; /contents/ escribe en main si no lleva otra rama.
        $toBranch = $a -match '(-f|-F|--field|--raw-field)(\s+|=)?branch=[''"]?(?!(main|master)[''"]?(\s|$))[^\s''"]'
        $sensitive = $a -match '/rulesets|/branches/\S+/protection|/statuses/|/check-runs|/check-suites|/collaborators|/hooks\b|/git/refs|/merges\b|/actions/(permissions|secrets|variables)|/environments|/keys\b|/teams\b|(^|[\s''"]|api\.github\.com)/?repos/[^/\s''"]+/[^/\s''"]+/?[''"]?(\s|$)|/contents/(\.github/|\.claude/|\.githooks/|CLAUDE\.md|\.mcp\.json|(docs/)?CODEOWNERS)' -or
            ($a -match '/contents/' -and -not $toBranch)
        $write = $a -match '(-X|--method)(\s*|=)(POST|PUT|PATCH|DELETE)\b' -or $a -match '(^|\s)(-[fF]|--field|--raw-field|--input)(\s|=|\S)'
        if ($sensitive -and $write) { return 'escritura por gh api a la configuración, los checks o la rama principal del repositorio' }
    }
    return $null
}

$ProtectedPathPattern = '(^|/)\.github/workflows/|(^|/)\.claude/|(^|/)\.githooks/|(^|/)CLAUDE\.md$|(^|/)\.mcp\.json$|(^|/)CODEOWNERS$'
$ProtectedInCommandPattern = '\.github[\\/]workflows|\.github[\\/]?([\s''";&|)]|$)|\.claude/|\.claude\\|\.githooks|CLAUDE\.md|\.mcp\.json|CODEOWNERS'
$WriteIndicator = '>|\btee\b|\bsed\b[^;&|\n]*\s-i|\b(mv|cp|rm|truncate|touch|chmod|ln|dd|install|rsync)\b|\bgit\s+(?:-[Cc]\s*(?:"[^"]*"|''[^'']*''|\S+)\s+)*(rm|mv|checkout|restore|apply)\b|\b(python3?|perl|ruby|node|deno|pwsh|powershell)\b|Set-Content|Add-Content|Out-File|Remove-Item|Move-Item|Copy-Item|New-Item'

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

function Resolve-TargetPath([string] $path, [string] $dir) {
    # Ruta absoluta y normalizada; una relativa se toma desde el directorio de la sesión.
    $p = $path.Trim().Trim([char]39, [char]34)
    if ($p -match '^~([\\/]|$)') { $p = $HOME + $p.Substring(1) }
    if (-not [IO.Path]::IsPathRooted($p)) { $p = Join-Path $dir $p }
    return [IO.Path]::GetFullPath($p)
}

function Get-ExistingDir([string] $path) {
    # El directorio existente más cercano: el archivo, o hasta su carpeta, puede no existir todavía.
    $p = $path
    while ($p -and -not (Test-Path -LiteralPath $p -PathType Container)) {
        $parent = Split-Path -Parent $p
        if (-not $parent -or $parent -eq $p) { break }
        $p = $parent
    }
    return $p
}

function Get-CommandTargetDirs([string] $command, [string] $dir) {
    # Directorios donde un comando puede escribir: el de la sesión, los de git -C y cd, y los de las rutas absolutas.
    $token = '("[^"]+"|''[^'']+''|[^\s;&|<>()]+)'
    $paths = [System.Collections.Generic.List[string]]::new()
    foreach ($m in [regex]::Matches($command, '\bgit\s+(?:-c\s+\S+\s+)*-C\s*' + $token)) { $paths.Add($m.Groups[1].Value) }
    foreach ($m in [regex]::Matches($command, '(?<![\w.-])(?:cd|pushd|Set-Location|Push-Location)\s+(?:-(?:Literal)?Path\s+)?' + $token)) { $paths.Add($m.Groups[1].Value) }
    foreach ($m in [regex]::Matches($command, '(?<![\w.~/\\-])(?:/|~/|[A-Za-z]:[\\/])[^\s;&|<>()''"]*')) { $paths.Add($m.Value) }
    $dirs = [System.Collections.Generic.List[string]]::new()
    $dirs.Add($dir)
    foreach ($p in $paths) {
        $d = Get-ExistingDir (Resolve-TargetPath $p $dir)
        if ($d -and -not $dirs.Contains($d)) { $dirs.Add($d) }
    }
    return $dirs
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
    # (?<!<) descarta los here-strings (<<<); la comilla de cierre tiene que terminar la palabra (<<'EOF'X cierra en EOFX).
    $pattern = '(?ms)^(?<head>[^\n]*(?<!<)<<-?\s*(?<q>[''"])(?<tag>[^\s''"<>|;&()\\]+)\k<q>(?=[\s;&|<>]|$)[^\n]*)\n.*?^\t*\k<tag>$'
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
        # Une las continuaciones de línea antes de analizar (\ en bash, acento grave en PowerShell).
        # Primero se quitan los heredocs: una continuación dentro del cuerpo no debe comerse la línea de cierre.
        $command = (Remove-HeredocBodies ([string]$event.tool_input.command)) -replace '\\\r?\n', ' '
        if ($tool -eq 'PowerShell') { $command = $command -replace '`\r?\n', ' ' }
        $reason = Test-GitHooks $command $dir
        if (-not $reason) { $reason = Test-RepoSettings $command }
        if (-not $reason -and $command -match $ProtectedInCommandPattern -and $command -match $WriteIndicator -and
            @(Get-CommandTargetDirs $command $dir | Where-Object { Test-FactoryProject $_ }).Count -gt 0) {
            $reason = 'comando que escribe en una ruta protegida'
        }
    }
    elseif ($tool -in @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')) {
        $path = [string]$(if ($event.tool_input.file_path) { $event.tool_input.file_path } else { $event.tool_input.notebook_path })
        $target = Resolve-TargetPath $path $dir
        $targetDir = Get-ExistingDir (Split-Path -Parent $target)
        if ((Test-FactoryProject $targetDir) -and ((Get-RelativePath $target (Get-RepoRoot $targetDir)) -match $ProtectedPathPattern)) {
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
