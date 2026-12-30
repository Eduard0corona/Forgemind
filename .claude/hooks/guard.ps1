# Guarda de la fábrica (PLAN-003 §7). Hook PreToolUse de Claude Code.
# Lee el evento en JSON por stdin. Sale con 2 y un motivo en stderr para bloquear; con 0 para permitir.
# Falla cerrado: cualquier error interno también sale con 2.
#
# R1 (push a main) y R2 (secretos) los revisa git con los hooks de .githooks, que ven lo que de verdad se
# confirma o se empuja. Esta guarda cuida que esos hooks estén activos y que no se omitan:
#   RH commit, push, am, merge o pull con los hooks inactivos en el repositorio del cwd, de git -C <ruta> o
#      de un cd <ruta> && al inicio (si la ruta no se resuelve, o hay un cd en otra posición, se bloquea);
#      --no-verify, commit -n o am -n; cambios a core.hooksPath;
#      configuración de git por variables de entorno
# Reglas siempre activas:
#   R3 gh pr merge --admin; escrituras por gh api (REST o mutaciones de GraphQL) a rulesets, protección de
#      rama, statuses, check runs, colaboradores, webhooks, refs, merges y contenido en main
# Regla activa solo en proyectos de la fábrica (.claude/fabrica.json con "proyectoFabrica": true):
#   R4 edición de rutas protegidas (PLAN-003 §5, condición 4). El proyecto se decide por el repositorio del
#      archivo destino, no por el directorio de la sesión: en Edit y Write, por la ruta del archivo; en un comando,
#      por el directorio de la sesión, por cada ruta de git -C y cd, por las rutas absolutas del texto y por las
#      relativas que nombran una ruta protegida. Basta con que una sea de la fábrica.
#
# Es una segunda barrera: lee el texto del comando y no ve lo que lanza un script. La primera es GitHub.

$ErrorActionPreference = 'Stop'
# La clave core.hooksPath no distingue mayúsculas, pero el valor .githooks sí (en Linux, .GITHOOKS es otra carpeta).
# El argumento de -C no puede llevar $, acento grave, <( ni >(: bash expandiría ahí una sustitución que cambie la
# clave. Sin comillas, solo caracteres de ruta.
$HooksPathAllowed = '^\s*git\s+(-C\s+("[^"$`]*"|''[^'']*''|[\w./~:\\-]+)\s+)?config\s+(--local\s+)?((?i:core\.hooksPath)\s+\.githooks|(--get|--get-all)\s+(?i:core\.hooksPath))\s*$'

# Una invocación de git: con su ruta (también entre comillas, como "C:\Program Files\Git\cmd\git.exe"), como git.exe
# y sin distinguir mayúsculas en el nombre. Es la misma forma que reconoce Get-TargetRepoRoots.
$GitInvocation = '(?<![\w./\\:-])(?:"[^"\n]*[/\\]|''[^''\n]*[/\\]|[\w./\\:~-]*[/\\])?(?i:git(?:\.exe)?)[''"]?(?![\w.-])'
# Opciones globales de git antes del subcomando, una sola gramática para RH y R4. Las conocidas se leen por su aridad:
# sin valor (--no-pager, -P…), con valor (-C, -c, --git-dir, --attr-source…, separado o con =). Una desconocida se lee
# con y sin un valor separado (la regex prueba las dos lecturas), así que no corta el análisis y falla cerrado; una
# conocida sin valor nunca toma el subcomando como valor (git --no-pager commit -C <commit> no es -C <ruta>).
$GitNoValueOptions = '(?:-p|--paginate|-P|--no-pager|--no-replace-objects|--no-lazy-fetch|--no-optional-locks|--no-advice|--bare|--literal-pathspecs|--glob-pathspecs|--noglob-pathspecs|--icase-pathspecs|--exec-path|--html-path|--man-path|--info-path|-v|--version|-h|--help)(?=\s|$)'
$GitValueOptions = '--(?:git-dir|work-tree|namespace|attr-source|config-env|shallow-file|super-prefix)'
$GitOptionValue = '(?:"[^"]*"|''[^'']*''|[^-\s;&|][^\s;&|]*)'
$GitGlobalOptions = '(?:\s+(?:-[Cc]\s*(?:"[^"]*"|''[^'']*''|\S+)|' + $GitNoValueOptions + '|' + $GitValueOptions + '(?:=\S*|\s+' + $GitOptionValue + ')|--?[A-Za-z][^\s;&|=]*=\S*|(?!' + $GitNoValueOptions + ')--?[A-Za-z][^\s;&|]*(?:\s+' + $GitOptionValue + ')?))*'

function Test-GitHooks([string] $command, [string] $dir) {
    # git acepta prefijos únicos de una opción larga: --no-veri, --no-verif.
    if ($command -match '--no-veri(f(y)?)?\b') { return 'omitir los hooks de git con --no-verify' }
    if ($command -cmatch '\bcommit\b[^;&|\n]*\s-(?!-)[abd-ln-zABDEG-Z]*n') { return 'omitir los hooks de git con commit -n' }
    # En git am, -n y cualquier prefijo de --no-verify desde --no-v (am no tiene otra opción --no-v…) omiten
    # pre-applypatch (R2 en am). am tiene que ser el subcomando de git, que puede ir con su ruta, como git.exe y con
    # opciones globales antes (-C, -c, --no-pager, -P, y --git-dir, --work-tree, --namespace, --attr-source, --config-env o --shallow-file con el valor separado).
    if ($command -cmatch ($GitInvocation + $GitGlobalOptions + '\s+am\b[^;&|\n]*\s(?:-(?!-)[A-Za-z0-9]*n|--no-v)')) { return 'omitir los hooks de git con am -n o --no-verify' }
    # Cada comando que nombra core.hooksPath tiene que ser solo activarlo (.githooks) o leerlo (--get, --get-all).
    foreach ($segment in ($command -split '&&|\|\||[;|\n]')) {
        if ($segment -match 'core\.hookspath' -and $segment -cnotmatch $HooksPathAllowed) { return 'cambio a core.hooksPath' }
    }
    if ($command -cmatch '\bGIT_CONFIG_(PARAMETERS|COUNT|KEY_|VALUE_|GLOBAL|SYSTEM|NOSYSTEM)') { return 'configuración de git por variables de entorno' }
    # am, merge y pull también crean commits; R2 corre en ellos con pre-applypatch y pre-merge-commit.
    if ($command -match '\bgit\b' -and $command -match '\b(commit|push|am|merge|pull)\b') {
        $roots = Get-TargetRepoRoots $command $dir
        if ($null -eq $roots) { return 'commit, push, am, merge o pull en un repositorio que no se pudo resolver (ruta en variable, de red, inexistente o fuera de git)' }
        foreach ($root in $roots) {
            $hasHooks = Test-Path (Join-Path $root '.githooks/pre-commit')
            if ($hasHooks -and (& git -C $root config --get core.hooksPath 2>$null) -cne '.githooks') {
                return 'commit, push, am, merge o pull con los hooks de git inactivos; actívalos con: git config core.hooksPath .githooks'
            }
        }
    }
    return $null
}

# Quita comillas a una ruta del comando y la resuelve contra $base. Devuelve $null si no se puede resolver
# sin ejecutar nada: variables, sustituciones, comodines o una ruta que no existe.
function Resolve-CommandPath([string] $raw, [string] $base) {
    $p = $raw
    if ($p -match '^''([^'']*)''$') { $p = $Matches[1] }
    elseif ($p -match '^"([^"]*)"$') { $p = $Matches[1] }
    if (-not $p -or $p -match '[$`%*?\[\]{}()<>!"'']') { return $null }
    # Una ruta de red (//servidor/recurso, \\servidor\recurso) no se resuelve: en Windows, Test-Path abriría SMB o WebDAV.
    if ((Test-UncPath $p) -or ($p -match '^[\\/]{2}')) { return $null }
    # Git Bash en Windows escribe C:\x como /c/x; para .NET, /c/x sería C:\c\x.
    if ($IsWindows) { $p = $p -replace '^/([a-zA-Z])(/|$)', '$1:/' }
    if ($p -eq '~' -or $p.StartsWith('~/')) { $p = $HOME + $p.Substring(1) }
    elseif ($p.StartsWith('~')) { return $null }
    if (-not [IO.Path]::IsPathRooted($p)) { $p = Join-Path $base $p }
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { return $null }
    return (Resolve-Path -LiteralPath $p).Path
}

# Tapa el texto de un mensaje (-m, --body...): no es una invocación, y un «git -C <ruta>» o un «cd» mencionado
# ahí no debe contar. Recorre el comando de izquierda a derecha: cada cadena entre comillas se consume entera, y
# solo se tapa la que abre el argumento de la opción; así la comilla que cierra una cadena terminada en -m (como
# git config alias.ci "commit -m") nunca abre un mensaje. El argumento puede ser "$(cat <<'EOF' ... EOF)", cuyo
# cuerpo lleva comillas dobles. Lo que va entre comillas en otros lugares (bash -c "...") sí se revisa.
function Hide-MessageText([string] $command) {
    $opt = '(?:^|(?<=\s))(?:-m|--message|--body|--title|-b|-t|--notes)(?:\s+|=)?'
    $heredoc = "`"\`$\(cat\s*<<-?\s*(?<q>['`"])(?<t>[^'`"\s]+)\k<q>[ \t]*(?:\n(?!\t*\k<t>[ \t]*\n)[^\n]*)+\n\t*\k<t>[ \t]*\n\s*\)`""
    # En PowerShell, \ no escapa: el escape es el acento grave y una comilla se duplica ("" o '').
    # Con el escape de bash, "C:\repo\" seguiría hasta la siguiente comilla y taparía el comando que sigue.
    $quoted = if ($script:tool -eq 'PowerShell') { "`"(?:[^`"``]|``.|`"`")*`"|'(?:[^']|'')*'" } else { "`"(?:[^`"\\]|\\.)*`"|'[^']*'" }
    $evaluator = {
        param($m)
        $v = $m.Groups['v']
        if (-not $v.Success) { return $m.Value }
        # Entre comillas dobles, bash expande $(...) y el acento grave, y PowerShell expande $(...): eso se ejecuta y
        # se revisa. Solo se tapa el heredoc de cat con la etiqueta entre comillas, cuyo cuerpo es texto.
        $expands = if ($script:tool -eq 'PowerShell') { '\$\(' } else { '\$\(|`' }
        # El heredoc cuenta solo si coincidió la alternativa $heredoc (etiqueta entre comillas y )" justo después): un
        # heredoc sin comillas, o una $(...) después del suyo, cae en $quoted y se revisa.
        if ($v.Value[0] -eq [char]34 -and -not $m.Groups['q'].Success -and $v.Value -match $expands) { return $m.Value }
        $m.Value.Substring(0, $v.Index - $m.Index) + [string]$v.Value[0] + ('x' * ($v.Length - 2)) + [string]$v.Value[-1]
    }
    return [regex]::Replace($command, "(?s)$opt(?<v>$heredoc|$quoted)|$quoted", $evaluator)
}

# Raíces de los repositorios donde el comando confirmaría o empujaría: la de cada git -C <ruta> y, si no
# hay, la del directorio actual o la de un cd <ruta> && al inicio. Devuelve $null si alguna no se resuelve,
# también si hay un cd (o pushd, Set-Location) en otra posición: cambiaría el repositorio a mitad del comando.
function Get-TargetRepoRoots([string] $command, [string] $dir) {
    $base = $dir
    $pathToken = '''[^'']*''|"[^"]*"|[^\s;&|]+'
    $command = Hide-MessageText $command
    $rest = $command
    if ($command -match "^\s*cd\s+(?<p>$pathToken)\s*(&&|;)") {
        $base = Resolve-CommandPath $Matches['p'] $dir
        if (-not $base) { return $null }
        $rest = $command.Substring($Matches[0].Length)
    }
    elseif ($command -match '^\s*cd\b') { return $null }
    # Separadores tras los que empieza un comando: ; & | ( { ` ! salto de línea, $(, las palabras then, do, else,
    # y una comilla (bash -c "cd ...", sh -c 'cd ...'); lo tapado de los mensajes ya no tiene comillas internas.
    if ($rest -match '(?:^|[;&|({`!\n"'']|\$\(|\b(?:then|do|else)\s)\s*(?:cd|chdir|pushd|popd|Set-Location|Push-Location|Pop-Location|sl)(?:\s|$|;)') { return $null }
    # env -C <ruta> / env --chdir=<ruta> (GNU) también corre el comando en otro directorio.
    if ($rest -match '\benv\b[^;&|\n]*\s(?:-C|--chdir)\b') { return $null }
    $roots = @()
    $usesBase = $false
    # Solo las opciones globales, antes del subcomando: commit -C <commit> es otra cosa.
    # git puede ir con su ruta (/usr/bin/git, "C:\Program Files\Git\cmd\git.exe") o como git.exe.
    # La misma gramática que $GitGlobalOptions: cualquier otra opción con o sin un valor separado (--namespace x -C …).
    $globalOpts = "(?:\s+(?:-C\s*(?:$pathToken)|-c\s*(?:$pathToken)|$GitNoValueOptions|$GitValueOptions(?:=\S*|\s+(?:$pathToken))|--?[A-Za-z][^\s;&|=]*=\S*|(?!$GitNoValueOptions)--?[A-Za-z][^\s;&|]*(?:\s+$GitOptionValue)?))*"
    $gitCmd = '(?<![\w./\\:-])(?:"[^"\n]*[/\\]|''[^''\n]*[/\\]|[\w./\\:~-]*[/\\])?(?i:git(?:\.exe)?)[''"]?(?![\w.-])'
    # El nombre no distingue mayúsculas (Git, GIT.EXE resuelven a git.exe en Windows); -C y -c sí.
    foreach ($m in [regex]::Matches($command, "$gitCmd(?<opts>$globalOpts)")) {
        # --git-dir cambia el repositorio donde se confirma: el que contiene ese .git (su configuración decide los
        # hooks). Con solo --work-tree, git busca el repositorio desde el directorio actual, así que se revisa la base.
        # Si --git-dir no se resuelve, no termina en .git, no coincide con --work-tree o va con -C, se bloquea.
        $opts = $m.Groups['opts'].Value
        $workTree = [regex]::Match($opts, "(?:^|\s)--work-tree(?:\s+|=)(?<p>$pathToken)")
        $gitDirOpt = [regex]::Match($opts, "(?:^|\s)--git-dir(?:\s+|=)(?<p>$pathToken)")
        if ($opts -match '(?:^|\s)--git-dir\b') {
            if ($opts -match '(?:^|\s)-C' -or -not $gitDirOpt.Success) { return $null }
            $g = Resolve-CommandPath $gitDirOpt.Groups['p'].Value $base
            if (-not $g -or (Split-Path -Leaf $g) -ne '.git') { return $null }
            $fromGitDir = Split-Path -Parent $g
            $root = (& git -C $fromGitDir rev-parse --show-toplevel 2>$null)
            if ($LASTEXITCODE -ne 0 -or -not $root -or (Resolve-Path -LiteralPath $fromGitDir).Path -ne (Resolve-Path -LiteralPath $root).Path) { return $null }
            if ($workTree.Success) {
                $wt = Resolve-CommandPath $workTree.Groups['p'].Value $base
                if (-not $wt -or (Resolve-Path -LiteralPath $wt).Path -ne (Resolve-Path -LiteralPath $root).Path) { return $null }
            }
            $roots += $root
            continue
        }
        $paths = [regex]::Matches($m.Groups['opts'].Value, "(?:^|\s)-C\s*(?<p>$pathToken)")
        if ($paths.Count -eq 0) { $usesBase = $true; continue }
        $current = $base
        foreach ($c in $paths) {
            $current = Resolve-CommandPath $c.Groups['p'].Value $current
            if (-not $current) { return $null }
        }
        $root = (& git -C $current rev-parse --show-toplevel 2>$null)
        if ($LASTEXITCODE -ne 0 -or -not $root) { return $null }
        $roots += $root
    }
    if ($usesBase -or $roots.Count -eq 0) { $roots += Get-RepoRoot $base }
    return $roots
}

function Test-RepoSettings([string] $command) {
    if ($command -match '\bgh\s+pr\s+merge\b[^;&|\n]*--admin') { return 'gh pr merge --admin' }
    if ($command -match '\bgh\s+repo\s+(edit|delete|rename|archive|unarchive)\b') { return 'cambio a la configuración del repositorio con gh repo' }
    if ($command -match '\bgh\s+(secret|variable)\s+(set|delete|remove)\b|\bgh\s+repo\s+deploy-key\s+(add|delete)\b|\bgh\s+workflow\s+(disable|enable)\b') {
        return 'cambio a secretos, variables, deploy keys o workflows del repositorio con gh'
    }
    if ($command -match '\bgh\s+api\b[^;&|\n]*\bgraphql\b' -and $command -match '\bmutation\b' -and
        $command -match 'BranchProtectionRule|Ruleset|CheckRun|CheckSuite|Collaborator|Bypass|updateRepository|deleteRepository|archiveRepository|createCommitOnBranch|mergeBranch|updateRefs?|createRef|deleteRef|updateTeamsRepository|Environment') {
        # createCommitOnBranch, mergeBranch y las de refs equivalen a /contents/, /merges y /git/refs por REST;
        # updateTeamsRepository y create/update/deleteEnvironment, a /teams y /environments.
        return 'mutación de GraphQL sobre la configuración, los checks o las ramas del repositorio'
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

$ProtectedPathPattern = '(^|/)\.github/workflows/|(^|/)\.github/claude-review\.json$|(^|/)\.github/scripts/|(^|/)\.claude/|(^|/)\.githooks/|(^|/)CLAUDE\.md$|(^|/)\.mcp\.json$|(^|/)CODEOWNERS$'
# Separadores repetidos y segmentos . (.github//workflows, .github\\workflows, .github/./workflows) cuentan.
# Un comodín (*, ?, [ o {) en una ruta de .github (con la barra: api.github.com/…?x es un dominio), o justo después de .claude o de CLAUDE., se puede expandir a una
# ruta protegida y también cuenta.
$ProtectedInCommandPattern = '\.github(?:[\\/]+\.(?=[\\/]))*[\\/]+(?:workflows|scripts|claude-review)|\.github(?:[\\/]+\.(?=[\\/]))*[\\/]*([\s''";&|),}]|$)|\.github(?:[\\/]+\.(?=[\\/]))*[\\/]+[^\s''";&|]*[*?\[{]|\.github[*?\[{]|\.claude([\\/]|[\s''";&|),}*?\[{]|$)|\.githooks|CLAUDE\.(md|[*?\[{])|\.mcp\.json|CODEOWNERS'
# Un comodín después de un prefijo de dos o más caracteres de un nombre protegido (.githoo*, .git*, CLAUDE*,
# CLAUDE?md, .mcp*, CODEOWN*) se puede expandir a él.
$ProtectedGlobPrefixes = foreach ($name in '.github', '.githooks', '.claude', '.mcp.json') {
    for ($i = 2; $i -le $name.Length; $i++) { [regex]::Escape($name.Substring(0, $i)) }
}
$ProtectedInCommandPattern += '|(?<![\w.-])(?:' + (($ProtectedGlobPrefixes | Sort-Object -Unique) -join '|') + ')[*?\[{]'
# CLAUDE.md y CODEOWNERS se escriben en mayúsculas: sus prefijos distinguen mayúsculas en cualquier posición (code[0-9]+
# de una regex no cuenta). En minúsculas (en Windows, claude* se expande a CLAUDE.md) cuentan solo como argumento
# entero y sin comillas.
$UpperGlobPrefixes = @(foreach ($name in 'CLAUDE.md', 'CODEOWNERS') {
    for ($i = 2; $i -le $name.Length; $i++) { [regex]::Escape($name.Substring(0, $i)) }
}) | Sort-Object -Unique
$ProtectedInCommandPattern += '|(?<![\w.-])(?-i:' + ($UpperGlobPrefixes -join '|') + ')[*?\[{]'
$ProtectedInCommandPattern += '|(?<=^|[\s;&|])(?:' + ($UpperGlobPrefixes -join '|') + ')[*?\[{][^\s;&|)''"]*(?=$|[\s;&|)])'
# Con un solo carácter (.* o C*), solo como argumento entero: dentro de una regex o de un filtro de jq (s/a.*b/,
# '.[0]') no es una ruta.
$ProtectedInCommandPattern += '|(?<=^|[\s;&|(''"])(?:\.|C)[*?](?=$|[\s;&|)''"])'
# Los alias cortos (del, ni, mi, copy…) cuentan solo en posición de comando: en un mensaje son palabras comunes.
$WriteIndicator = '>|\btee\b|\bsed\b[^;&|\n]*\s(?:-[A-Za-z]*i|--in-place)|\[(?:System\.)?IO\.File\]::(?:Write|Append|Delete|Copy|Move|Replace|Create|Open|SetAttributes)|\b(mv|cp|rm|truncate|touch|chmod|ln|dd|install|rsync)\b|' + $GitInvocation + $GitGlobalOptions + '\s+(rm|mv|checkout|restore|apply)\b|\b(python3?|perl|ruby|node|deno|pwsh|powershell)\b|Set-Content|Add-Content|Out-File|Remove-Item|Move-Item|Copy-Item|New-Item|Rename-Item|Clear-Content|(?:^|[;&|(){\n=`!]|\b(?:if|elif|while|until|then|do|else|sudo|xargs|exec|command|nohup|time)\s)\s*(rmdir|rd|del|erase|ri|rni|ren|unlink|shred|copy|move|cpi|mi|ni|ac|xcopy|robocopy|patch)\b'

function Get-RepoRoot([string] $dir) {
    $root = (& git -C $dir rev-parse --show-toplevel 2>$null)
    if ($LASTEXITCODE -eq 0 -and $root) { return $root }
    return $dir
}

# Estado del marcador: 'fabrica' con "proyectoFabrica": true, 'externo' sin marcador o con false, e 'indeterminado'
# si está vacío, no es JSON o proyectoFabrica no es booleano.
# 'archivo', 'ausente' o 'indeterminado'. Solo un ItemNotFoundException demuestra la ausencia; un error de acceso o
# del proveedor, o un objeto que no es un archivo, quedan indeterminados.
function Get-PathKind([string] $path) {
    try { $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop }
    catch [System.Management.Automation.ItemNotFoundException] {
        # En Unix, .NET puede reportar como inexistente un archivo al que no se tiene acceso (EACCES). La ausencia solo
        # queda demostrada si la carpeta existente más cercana (la del marcador o, si falta .claude, la del proyecto)
        # se puede listar; si no, queda indeterminada.
        $parent = [IO.Path]::GetDirectoryName($path)
        while ($parent -and -not [IO.Directory]::Exists($parent)) { $parent = [IO.Path]::GetDirectoryName($parent) }
        if (-not $parent) { return 'indeterminado' }
        try { $null = [IO.Directory]::EnumerateFileSystemEntries($parent) | Select-Object -First 1 }
        catch { return 'indeterminado' }
        return 'ausente'
    }
    catch { return 'indeterminado' }
    if ($item -is [System.IO.FileInfo]) { return 'archivo' }
    return 'indeterminado'
}
function Get-MarkerState([string] $marker) {
    $kind = Get-PathKind $marker
    if ($kind -eq 'ausente') { return 'externo' }
    if ($kind -ne 'archivo') { return 'indeterminado' }
    try { $value = (Get-Content -LiteralPath $marker -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop).proyectoFabrica }
    catch { return 'indeterminado' }
    if ($value -is [bool]) { if ($value) { return 'fabrica' } else { return 'externo' } }
    return 'indeterminado'
}
# Estado del proyecto de una carpeta. En un repositorio, el marcador de su raíz. Fuera de uno (git dice «not a git
# repository»), el primer marcador de las carpetas padre. Cualquier otro error de git (dubious ownership, permisos)
# deja el destino indeterminado. No se cambia la configuración de git para leerlo.
function Get-ProjectState([string] $dir) {
    $savedLang = $env:LC_ALL
    $env:LC_ALL = 'C'
    try {
        $errors = [System.Collections.Generic.List[string]]::new()
        $root = & git -C $dir rev-parse --show-toplevel 2>&1 | ForEach-Object {
            if ($_ -is [System.Management.Automation.ErrorRecord]) { $errors.Add("$_") } else { "$_" }
        }
        $code = $LASTEXITCODE
    }
    finally { $env:LC_ALL = $savedLang }
    if ($code -eq 0 -and $root) { return Get-MarkerState (Join-Path ([string]$root) '.claude/fabrica.json') }
    # Dentro de la carpeta .git (la de --git-dir), el proyecto es el de la carpeta que la contiene.
    if ((& git -C $dir rev-parse --is-inside-git-dir 2>$null) -eq 'true') {
        $gitDir = & git -C $dir rev-parse --absolute-git-dir 2>$null
        if ($LASTEXITCODE -eq 0 -and $gitDir -and (Split-Path -Leaf $gitDir) -eq '.git') {
            return Get-MarkerState (Join-Path (Split-Path -Parent $gitDir) '.claude/fabrica.json')
        }
        return 'indeterminado'
    }
    if (-not (($errors -join "`n") -match 'not a git repository')) { return 'indeterminado' }
    $d = $dir
    while ($d) {
        $marker = Join-Path $d '.claude/fabrica.json'
        if ((Get-PathKind $marker) -ne 'ausente') { return Get-MarkerState $marker }
        $parent = [IO.Path]::GetDirectoryName($d)
        if (-not $parent -or $parent -eq $d) { break }
        $d = $parent
    }
    return 'externo'
}
# Falla cerrado: un destino indeterminado cuenta como de la fábrica.
function Test-FactoryProject([string] $dir) {
    return (Get-ProjectState $dir) -ne 'externo'
}

function Resolve-TargetPath([string] $path, [string] $dir) {
    # Ruta absoluta y normalizada; una relativa se toma desde el directorio de la sesión.
    $p = $path.Trim().Trim([char]39, [char]34)
    # Git Bash en Windows escribe C:\x como /c/x; para .NET, /c/x sería C:\c\x.
    if ($IsWindows) { $p = $p -replace '^/([a-zA-Z])(/|$)', '$1:/' }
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

function Test-UncPath([string] $path) {
    # //servidor/recurso o \\servidor\recurso. No se resuelve: en Windows, tocarla abre una conexión SMB o WebDAV.
    # Solo con forma de //servidor/recurso: un texto como "\\d+" o "// nota" no es una ruta de red.
    # \\?\UNC\servidor\recurso (ruta de red larga de Windows) y \\servidor@SSL\…, \\servidor@8080\… (WebDAV) también.
    return $path.Trim().Trim([char]39, [char]34) -match '^[\\/]{2}[\w.$-]+(?:@SSL)?(?:@\d+)?[\\/][^\\/\s]|^\\\\[?.]\\UNC\\'
}

# Documentos de reglas que lista la configuración de la revisión del proyecto (.github/claude-review.json): también son
# rutas protegidas (PLAN-003 §5, condición 4). Se toman las rutas con extensión de documento que aparecen en el texto
# del archivo, sin interpretar el JSON: si la lista cambia de campo, se protege de más, nunca de menos. Sin el archivo
# no hay documentos; si existe y no se puede leer, devuelve $null (indeterminado) y quien llama bloquea.
# Raíz del proyecto para la configuración de la revisión: la del repositorio o, fuera de uno, la carpeta del marcador
# más cercano (como Get-ProjectState). Si no hay ninguna, la propia carpeta.
function Get-ProjectRoot([string] $dir) {
    $root = (& git -C $dir rev-parse --show-toplevel 2>$null)
    if ($LASTEXITCODE -eq 0 -and $root) { return [string]$root }
    $d = $dir
    while ($d) {
        if ((Get-PathKind (Join-Path $d '.claude/fabrica.json')) -ne 'ausente') { return $d }
        $d = [IO.Path]::GetDirectoryName($d)
    }
    return $dir
}

function Get-ReviewRuleDocs([string] $root) {
    $config = Join-Path $root '.github/claude-review.json'
    $kind = Get-PathKind $config
    if ($kind -eq 'ausente') { return ,@() }
    if ($kind -ne 'archivo') { return $null }
    try { $text = Get-Content -LiteralPath $config -Raw -ErrorAction Stop } catch { return $null }
    if ($null -eq $text) { return ,@() }
    # Con . al inicio de un segmento (.github/REVIEW.md, ./docs/x.md) y sin distinguir mayúsculas en la extensión.
    $docs = @(foreach ($m in [regex]::Matches($text, '(?i)(?<![\w/\\.-])(?:\.{1,2}[\\/])*\.?[\w-][\w.-]*(?:[\\/][\w.-]+)*\.(?:md|markdown|txt|rst|adoc|json|ya?ml)(?![\w-])')) {
        ($m.Value -replace '\\', '/') -replace '^(?:\./)+', ''
    })
    return ,$docs
}

# ¿Nombra el comando alguno de los documentos? Por la ruta relativa, por su nombre suelto, por una carpeta que lo
# contiene (también una carpeta de otra ruta con el mismo nombre: cp -r ../otro/docs .) o por un comodín que se puede expandir a él (las llaves cuentan siempre).
function Test-CommandNamesDoc([string] $command, [string[]] $docs) {
    if (-not $docs) { return $false }
    $tokens = @(foreach ($m in [regex]::Matches($command, '"([^"]+)"|''([^'']+)''|([^\s;&|<>()''"]+)')) {
        $v = if ($m.Groups[1].Success) { $m.Groups[1].Value } elseif ($m.Groups[2].Success) { $m.Groups[2].Value } else { $m.Groups[3].Value }
        (($v -replace '\\', '/') -replace '^(?:\./)+', '').TrimEnd('/')
    })
    foreach ($t in $tokens) {
        if (-not $t -or $t -eq '.') { continue }
        $tLeaf = ($t -split '/')[-1]
        foreach ($d in $docs) {
            $dLeaf = ($d -split '/')[-1]
            if ($t -eq $d -or $t.EndsWith('/' + $d) -or $tLeaf -eq $dLeaf -or $d.StartsWith($t + '/') -or $d.StartsWith($tLeaf + '/')) { return $true }
            if ($t -match '[*?\[{]') {
                if ($t -match '\{') { return $true }
                if ($d -like $t -or $dLeaf -like $tLeaf -or $d -like ('*/' + $t)) { return $true }
            }
        }
    }
    return $false
}

function Get-CommandTargetDirs([string] $command, [string] $dir) {
    # Directorios donde un comando puede escribir: el de la sesión, los de git -C y cd, los de las rutas absolutas,
    # los de las rutas pegadas a una opción y los de las rutas relativas que nombran una ruta protegida
    # (../otro-clon/.github/workflows/ci.yml). Los cd se componen: cada ruta relativa se resuelve desde la sesión y
    # desde cada directorio de cd o git -C anterior (cd .. && cd clon). Se revisa de más, nunca de menos.
    $token = '("[^"]+"|''[^'']+''|[^\s;&|<>()]+)'
    $cdPaths = [System.Collections.Generic.List[object]]::new()
    $paths = [System.Collections.Generic.List[string]]::new()
    # git con su ruta o como git.exe, y opciones globales antes de -C, como en Get-TargetRepoRoots.
    foreach ($m in [regex]::Matches($command, $GitInvocation + '(?<opts>' + $GitGlobalOptions + ')')) {
        # Cada -C del bloque, en orden (git los compone), y --work-tree y --git-dir con el valor separado o con =.
        # De --git-dir se toma también la carpeta padre (../clon/.git es el repositorio ../clon).
        $opts = $m.Groups['opts']
        foreach ($o in [regex]::Matches($opts.Value, '(?:^|\s)(?:-C\s*|--work-tree(?:\s+|=))(?<p>"[^"]*"|''[^'']*''|\S+)|(?:^|\s)--git-dir(?:\s+|=)(?<g>"[^"]*"|''[^'']*''|\S+)')) {
            $at = $opts.Index + $o.Index
            if ($o.Groups['p'].Success) { $cdPaths.Add(@($at, $o.Groups['p'].Value)) }
            else {
                $g = $o.Groups['g'].Value.Trim([char]39, [char]34)
                $cdPaths.Add(@($at, $g))
                $parent = Split-Path -Parent $g
                if ($parent) { $cdPaths.Add(@($at, $parent)) } else { $cdPaths.Add(@($at, '.')) }
            }
        }
    }
    # Los cmdlets y alias de PowerShell no distinguen mayúsculas.
    foreach ($m in [regex]::Matches($command, '(?i)(?<![\w.-])(?:cd|chdir|pushd|sl|Set-Location|Push-Location)\s+(?:(?:-[A-Za-z@]+|--)\s+)*' + $token)) { $cdPaths.Add(@($m.Index, $m.Groups[1].Value)) }
    # Un cd, chdir o pushd sin argumento va al home (cd && …, cd; …).
    foreach ($m in [regex]::Matches($command, '(?i)(?<![\w.-])(?:cd|chdir|pushd)(?=\s*(?:$|[;&|\n)]))')) { $cdPaths.Add(@($m.Index, '~')) }
    # env -C <ruta> y env --chdir <ruta> cambian el directorio del comando que lanzan.
    foreach ($m in [regex]::Matches($command, '\benv\b[^;&|\n]*?\s(?:-C\s*|--chdir(?:\s+|=))' + $token)) { $cdPaths.Add(@($m.Index, $m.Groups[1].Value)) }
    # Una ruta pegada a una opción: dd of=<ruta>, --output=<ruta>.
    # También con : en PowerShell (-Path:<ruta>, -Destination:<ruta>) y en -t<dir> de cp, mv e install.
    foreach ($m in [regex]::Matches($command, '(?:^|\s)-[A-Za-z][\w-]*:(?<p>[^\s;&|<>()''"]+)|(?:^|\s)-t(?<p>[^\s;&|<>()''"-][^\s;&|<>()''"]*)')) { $paths.Add($m.Groups['p'].Value) }
    foreach ($m in [regex]::Matches($command, '(?:^|\s)(?:--?[\w-]+|[A-Za-z]\w*)=(?<p>[^\s;&|<>()''"]+)')) { $paths.Add($m.Groups['p'].Value) }
    foreach ($m in [regex]::Matches($command, '(?<![\w.~/\\:-])(?:/|~/|[A-Za-z]:[\\/])[^\s;&|<>()''"]*')) { $paths.Add($m.Value) }
    foreach ($m in [regex]::Matches($command, '[^\s;&|<>()''"]+')) { if ($m.Value -match $ProtectedInCommandPattern) { $paths.Add($m.Value) } }
    # Cualquier argumento con forma de ruta (../clon/, x/y, ..): el destino de una copia casi nunca nombra la ruta
    # protegida, la nombra el origen (cp CLAUDE.md ../clon/).
    foreach ($m in [regex]::Matches($command, '[^\s;&|<>()''"]+')) { if ($m.Value -match '[\\/]|^\.\.$') { $paths.Add($m.Value) } }
    # Un destino escrito como nombre suelto (cp -r x/.github clon) también puede ser otro clon: los argumentos que no
    # son opciones se resuelven desde la sesión y desde cada base de un cd, pushd, env -C o git -C.
    # Solo nombres de carpeta: sin :, [, ], comodines, $, llaves ni acento grave ([IO.File]::…, $x, *.tmp no lo son).
    foreach ($m in [regex]::Matches($command, '(?<=^|[\s;&|()])[^\s;&|<>()''"=:\[\]*?$`{}-][^\s;&|<>()''"=:\[\]*?$`{}]*(?=$|[\s;&|<>()])')) { $paths.Add($m.Value) }
    # Una ruta entre comillas es un solo token, aunque tenga espacios (C:\Users\Ana Ruiz\…, /home/u/mis repos/…).
    foreach ($m in [regex]::Matches($command, '"(?<p>[^"\n]+)"|''(?<p>[^''\n]+)''')) {
        $q = $m.Groups['p'].Value
        if ($q -match '^(?:/|~/|[A-Za-z]:[\\/]|\\\\)|[\\/]|^\.\.$' -or $q -match $ProtectedInCommandPattern) { $paths.Add($q) }
    }
    $dirs = [System.Collections.Generic.List[string]]::new()
    $dirs.Add($dir)
    $bases = [System.Collections.Generic.List[string]]::new()
    $bases.Add($dir)
    # Una URL no es una ruta. Una ruta UNC o ~usuario/… cuentan como de la fábrica sin consultarlas (marca unc:).
    $add = {
        param([string] $p, [bool] $isBase)
        if ($p -match '://') { return }
        if (Test-UncPath $p) { if (-not $dirs.Contains('unc:')) { $dirs.Add('unc:') }; return }
        # ~usuario/… es el home de otro usuario, que la guarda no resuelve: cuenta como de la fábrica, igual que UNC.
        if ($p.Trim().Trim([char]39, [char]34) -match '^~[^\\/\s]') { if (-not $dirs.Contains('unc:')) { $dirs.Add('unc:') }; return }
        # \\?\C:\… y \\.\C:\… de Windows son rutas locales con prefijo; otro texto con dos barras al inicio no es
        # una ruta, y no se resuelve (en Windows sería una consulta de red).
        $p = $p.Trim().Trim([char]39, [char]34) -replace '^\\\\[?.]\\', ''
        # Tres o más barras al inicio (///home/…): en Linux equivalen a /. No se resuelve, y cuenta como de la fábrica.
        if ($p -match '^[\\/]{3}') { if (-not $dirs.Contains('unc:')) { $dirs.Add('unc:') }; return }
        if ($p -match '^[\\/]{2}') { return }
        foreach ($b in @($bases)) {
            $d = Get-ExistingDir (Resolve-TargetPath $p $b)
            if ($d -and -not $dirs.Contains($d)) { $dirs.Add($d) }
            if ($isBase -and $d -and -not $bases.Contains($d)) { $bases.Add($d) }
        }
    }
    foreach ($c in @($cdPaths | Sort-Object { $_[0] })) { & $add $c[1] $true }
    foreach ($p in $paths) { & $add $p $false }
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
            @(Get-CommandTargetDirs $command $dir | Where-Object { $_ -eq 'unc:' -or (Test-FactoryProject $_) }).Count -gt 0) {
            $reason = 'comando que escribe en una ruta protegida'
        }
        # Documentos de reglas de la revisión en los proyectos de la fábrica a los que llega el comando.
        if (-not $reason -and $command -match $WriteIndicator) {
            $targets = @(Get-CommandTargetDirs $command $dir)
            # Con un destino UNC, su configuración no se lee: un argumento con extensión de documento podría ser uno de reglas.
            # Solo cuenta el documento que está en la ruta de red: una URL o una ruta de red en el texto y un .md local, no.
            $uncDoc = @(foreach ($m in [regex]::Matches($command, '"([^"]+)"|''([^'']+)''|([^\s;&|<>()''"]+)')) {
                $v = @(@($m.Groups[1].Value, $m.Groups[2].Value, $m.Groups[3].Value) | Where-Object { $_ })[0]
                if (((Test-UncPath $v) -or $v -match '^~[^\\/\s]' -or $v -match '^[\\/]{3}') -and $v -match '(?i)\.(?:md|markdown|txt|rst|adoc|json|ya?ml)$') { $v }
            })
            if ($targets -contains 'unc:' -and $uncDoc.Count -gt 0) {
                $reason = 'comando que escribe un posible documento de reglas en una ruta de red'
            }
            foreach ($d in @($targets | Where-Object { -not $reason -and $_ -ne 'unc:' -and (Test-FactoryProject $_) })) {
                $projectRoot = Get-ProjectRoot $d
                $docs = Get-ReviewRuleDocs $projectRoot
                if ($null -eq $docs) { $reason = 'comando en un proyecto cuya configuración de la revisión no se pudo leer'; break }
                # Las rutas del comando se comparan también relativas a la raíz del proyecto (../docs/x.md desde src/).
                $relDocs = @($docs | ForEach-Object { $full = Join-Path $projectRoot $_; [IO.Path]::GetRelativePath($d, $full) -replace '\\', '/' })
                if ((Test-CommandNamesDoc $command $docs) -or (Test-CommandNamesDoc $command $relDocs)) { $reason = 'comando que escribe en un documento de reglas de la revisión'; break }
            }
        }
    }
    elseif ($tool -in @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')) {
        $path = [string]$(if ($event.tool_input.file_path) { $event.tool_input.file_path } else { $event.tool_input.notebook_path })
        # Se bloquea si el archivo es de un proyecto de la fábrica o si la sesión lo es, como en los comandos: desde la
        # fábrica tampoco se escribe una ruta protegida fuera de su repositorio (~/.claude/settings.json).
        # Una ruta UNC no se resuelve: cuenta como de la fábrica.
        if (Test-UncPath $path) {
            if (($path -replace '\\', '/') -match $ProtectedPathPattern) { $reason = "edición de una ruta protegida: $path" }
            # Su configuración de la revisión no se lee: un archivo con extensión de documento podría ser uno de reglas.
            elseif ($path -match '(?i)\.(?:md|markdown|txt|rst|adoc|json|ya?ml)$') { $reason = "edición de un posible documento de reglas en una ruta de red: $path" }
        }
        else {
            $target = Resolve-TargetPath $path $dir
            $targetDir = Get-ExistingDir (Split-Path -Parent $target)
            # Fuera de un repositorio, Get-RepoRoot devuelve la misma carpeta; ahí se revisa la ruta completa.
            $root = (& git -C $targetDir rev-parse --show-toplevel 2>$null)
            $rel = if ($LASTEXITCODE -eq 0 -and $root) { Get-RelativePath $target $root } else { $target -replace '\\', '/' }
            # Con la sesión en la fábrica también se revisa la ruta relativa a la raíz de la sesión, como antes de medirla
            # contra el repositorio del archivo: si esa raíz queda dentro de una ruta protegida (~/.claude versionado, un
            # clon bajo ~/.claude/plugins/), la relativa al archivo pierde el prefijo, y la de la sesión lo conserva
            # (fuera de la sesión queda la ruta completa). Un worktree en .claude/worktrees/ con la sesión adentro sigue
            # editándose, porque la raíz de la sesión es el worktree.
            $sessionRel = Get-RelativePath $target (Get-RepoRoot $dir)
            if (((Test-FactoryProject $dir) -and ($rel -match $ProtectedPathPattern -or $sessionRel -match $ProtectedPathPattern)) -or
                ((Test-FactoryProject $targetDir) -and $rel -match $ProtectedPathPattern)) {
                $reason = "edición de una ruta protegida: $path"
            }
            # Documentos de reglas que lista la configuración de la revisión del proyecto del archivo.
            elseif ((Test-FactoryProject $targetDir) -or (Test-FactoryProject $dir)) {
                $projectRoot = Get-ProjectRoot $targetDir
                $docs = Get-ReviewRuleDocs $projectRoot
                $projectRel = Get-RelativePath $target $projectRoot
                if ($null -eq $docs) { $reason = "edición en un proyecto cuya configuración de la revisión no se pudo leer: $path" }
                elseif ($docs -contains $projectRel -or $docs -contains $rel) { $reason = "edición de un documento de reglas de la revisión: $path" }
            }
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
