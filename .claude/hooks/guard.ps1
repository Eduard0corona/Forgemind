# Guarda de la fábrica (PLAN-003 §7). Hook PreToolUse de Claude Code.
# Lee el evento en JSON por stdin. Sale con 2 y un motivo en stderr para bloquear; con 0 para permitir.
# Falla cerrado: cualquier error interno también sale con 2.
#
# R1 (push a main) y R2 (secretos) los revisa git con los hooks de .githooks, que ven lo que de verdad se
# confirma o se empuja. Esta guarda cuida que esos hooks estén activos y que no se omitan:
#   RH commit, push, am, merge o pull con los hooks inactivos en el repositorio del cwd, de git -C <ruta> o
#      de un cd <ruta> && al inicio (si la ruta no se resuelve, o hay un cd en otra posición, se bloquea);
#      --no-verify o commit -n; cambios a core.hooksPath;
#      configuración de git por variables de entorno
# Reglas siempre activas:
#   R3 gh pr merge --admin; escrituras por gh api (REST o mutaciones de GraphQL) a rulesets, protección de
#      rama, statuses, check runs, colaboradores, webhooks, refs, merges y contenido en main
# Regla activa solo en proyectos de la fábrica (.claude/fabrica.json con "proyectoFabrica": true):
#   R4 edición de rutas protegidas (PLAN-003 §5, condición 4)
#
# Es una segunda barrera: lee el texto del comando y no ve lo que lanza un script. La primera es GitHub.

$ErrorActionPreference = 'Stop'

function Test-GitHooks([string] $command, [string] $dir) {
    # git acepta prefijos únicos de una opción larga: --no-veri, --no-verif.
    if ($command -match '--no-veri(f(y)?)?\b') { return 'omitir los hooks de git con --no-verify' }
    if ($command -cmatch '\bcommit\b[^;&|\n]*\s-(?!-)[abd-ln-zABDEG-Z]*n') { return 'omitir los hooks de git con commit -n' }
    if ($command -match 'core\.hookspath' -and $command -notmatch '^\s*git\s+config\s+(--local\s+)?core\.hooksPath\s+\.githooks\s*$') {
        return 'cambio a core.hooksPath'
    }
    if ($command -cmatch '\bGIT_CONFIG_(PARAMETERS|COUNT|KEY_|VALUE_|GLOBAL|SYSTEM|NOSYSTEM)') { return 'configuración de git por variables de entorno' }
    # am, merge y pull también crean commits; R2 corre en ellos con pre-applypatch y pre-merge-commit.
    if ($command -match '\bgit\b' -and $command -match '\b(commit|push|am|merge|pull)\b') {
        $roots = Get-TargetRepoRoots $command $dir
        if ($null -eq $roots) { return 'commit, push, am, merge o pull en un repositorio que no se pudo resolver (ruta en variable, inexistente o fuera de git)' }
        foreach ($root in $roots) {
            $hasHooks = Test-Path (Join-Path $root '.githooks/pre-commit')
            if ($hasHooks -and (& git -C $root config --get core.hooksPath 2>$null) -ne '.githooks') {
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
    # No se tapan el here-string de PowerShell (@'…'@) ni el heredoc de git commit -F -: su fin depende de cómo la
    # shell lee líneas y heredocs anteriores, y equivocarse taparía comandos. Un cd mencionado ahí bloquea (falso
    # positivo conocido; el mensaje puede ir en -m "…").
    # Las opciones cortas combinadas con m (-am, -sam, -vm, -qm) se tapan solo como mensaje de git commit, tag, merge
    # o stash, en el mismo comando. En otro contexto (bash -cm, bash -vm, foo -am "$(…)") la cadena puede ejecutarse
    # y se revisa.
    $opt = '(?:^|(?<=\s))(?<o>-[asvq]*m|--message|--body|--title|-b|-t|--notes)(?:[ \t]+|=)?'
    $heredoc = "`"\`$\(cat\s*<<-?\s*(?<q>['`"])(?<t>[^'`"\s]+)\k<q>[ \t]*(?:\n(?!\t*\k<t>[ \t]*\n)[^\n]*)+\n\t*\k<t>[ \t]*\n\s*\)`""
    # En PowerShell, \ no escapa: el escape es el acento grave y una comilla se duplica ("" o '').
    # Con el escape de bash, "C:\repo\" seguiría hasta la siguiente comilla y taparía el comando que sigue.
    $quoted = if ($script:tool -eq 'PowerShell') { "`"(?:[^`"``]|``.|`"`")*`"|'(?:[^']|'')*'" } else { "`"(?:[^`"\\]|\\.)*`"|'[^']*'" }
    $evaluator = {
        param($m)
        $v = $m.Groups['v']
        if (-not $v.Success) { return $m.Value }
        # En PowerShell, las comillas tipográficas también abren y cierran cadenas. Con una en el mensaje o antes de él
        # (en el prefijo que decide el comando del segmento) no se sabe qué cadenas se emparejan: no se tapa.
        if ($script:tool -eq 'PowerShell' -and $command.Substring(0, $m.Index + $m.Length) -match '[\u201C\u201D\u201E\u2018\u2019\u201A\u201B]') { return $m.Value }
        # En bash, $'…' admite \' adentro, y una comilla escapada (\' o \") es un carácter, no abre ni cierra una cadena:
        # con una antes del mensaje o en él tampoco se sabe qué cadenas se emparejan, así que no se tapa.
        if ($script:tool -ne 'PowerShell' -and $command.Substring(0, $m.Index + $m.Length) -match "\`$'|\\['`"]") { return $m.Value }
        # Frontera explícita por lista blanca: el mensaje solo se tapa si el texto de antes tiene solo letras, dígitos,
        # espacios, variables simples ($x) y . , : / = + @ % ; & | ' " ( ) { } < > - \. Cualquier otro carácter (un $ que
        # no sea de una variable simple, como ${ o $(, el acento grave, #, [, *, !…)
        # puede cambiar cómo se emparejan las comillas (expansiones, escapes, comentarios), así que no se tapa: una
        # construcción nueva falla cerrado sin tener que nombrarla. Además, en bash, una \ antes de una comilla o de
        # un salto de línea, o un heredoc cuyo cuerpo sigue en el comando (etiqueta sin comillas o con \, o entre
        # comillas que Remove-HeredocBodies no quitó); en PowerShell, --% (las comillas son literales hasta el fin de
        # línea) o un here-string.
        $before = $command.Substring(0, $m.Index)
        # El texto de antes incluye las cadenas anteriores tal cual: vaciarlas exigiría un análisis léxico por shell
        # (falso positivo conocido: un # en un mensaje anterior deja sin tapar los siguientes).
        if (($before -replace '\$\w+', '') -notmatch '^[\w\s.,:/=+@%;&|''"(){}<>\\-]*$') { return $m.Value }
        if ($script:tool -ne 'PowerShell') {
            # Una \ antes de una comilla, un salto de línea o un metacarácter (\; \& \| \( …) cambia cómo se leen las
            # comillas o los separadores; una \ seguida de espacio puede venir de unir \\ con el salto de línea, que en bash
            # sigue separando comandos; una llave puede ser una palabra literal, no un bloque; y el & o el | de >&, &> o >| son parte
            # de una redirección, no un separador. No se tapa.
            if ($before -match '\\[''"\r\n;&|(){}<>]|\\(?:\s|$)|<<-?[ \t]*\\|[{}]|[<>][&|]|&[<>]') { return $m.Value }
            # Con un \r en el comando (CRLF), bash lo toma como parte de la etiqueta y del cierre de un heredoc, y la
            # guarda no sabe qué cuerpo quitó: no se tapa.
            if ($command.Contains("`r")) { return $m.Value }
            # Gramática positiva del heredoc: cada << (no <<<) tiene que ser una etiqueta entre comillas que termina la
            # palabra, la misma forma que Remove-HeredocBodies, y su cierre ya no tiene que estar en el comando (el
            # cuerpo se quitó). Cualquier otro << deja el mensaje sin tapar.
            $strict = "(?<!<)<<-?\s*(?<q>['`"])(?<t>[^\s'`"<>|;&()\\]+)\k<q>(?=[\s;&|<>]|$)"
            $all = [regex]::Matches($before, '(?<!<)<<(?!<)').Count
            $ok = [regex]::Matches($before, $strict)
            if ($ok.Count -ne $all) { return $m.Value }
            foreach ($h in $ok) {
                # Remove-HeredocBodies solo quita el cuerpo cuando cat o tee lo escriben a un archivo; con otro
                # consumidor, o si queda en el comando una línea que se parece al cierre, el cuerpo sigue.
                $lineStart = $before.LastIndexOf("`n", $h.Index) + 1
                $headLine = ($command.Substring($lineStart) -split "`n", 2)[0]
                if ($headLine -notmatch '^\s*(cat\b[^|;&`$()]*>|tee\b)[^|;&`$()]*$') { return $m.Value }
                if (($headLine -replace "<<-?\s*['`"][^'`"]+['`"]", '') -match "['`"]") { return $m.Value }
                if ($command.Substring($h.Index) -match ('(?m)^[ \t]*' + [regex]::Escape($h.Groups['t'].Value) + '[ \t]*$')) { return $m.Value }
            }
        }
        elseif ($before -match '--%|@[''"]\s*[\r\n]') { return $m.Value }
        # Entre comillas dobles, bash expande $(...) y el acento grave, y PowerShell expande $(...): eso se ejecuta y
        # se revisa. Solo se tapa el heredoc de cat con la etiqueta entre comillas, cuyo cuerpo es texto.
        # En bash, cualquier $ que no sea una variable simple (${x@P}, $[…], $(…)) puede ejecutar código.
        $expands = if ($script:tool -eq 'PowerShell') { '\$\(' } else { '\$(?!\w)|`' }
        if ($v.Value[0] -eq [char]34 -and -not $m.Groups['q'].Success -and $v.Value -match $expands) { return $m.Value }
        # Una sustitución ($(…), acento grave, paréntesis) abre otro comando: no hereda el contexto del git anterior.
        # git o gh tienen que ser el comando del segmento: al inicio, después de asignaciones de variables, de una
        # palabra reservada o de un prefijo que lanza el comando siguiente (then, else, sudo, time, $x = …), y con su
        # ruta si la llevan. A=git bash -c -am "…" o sudo bash -c -m "…" no son mensajes de git.
        # $x = … es una asignación solo en PowerShell: en bash, $x sería el comando.
        $assign = if ($script:tool -eq 'PowerShell') { '\$\w+\s*=\s*|' } else { '' }
        $lead = '(?i)^\s*(?:\w+=\S*\s+|' + $assign + '(?:then|do|else|if|while|until|elif|time|command|builtin|sudo|exec|nohup)\s+|[!{&]\s*)*(?:[\w./\\:~-]*[/\\])?'
        # El segmento se mide sin las cadenas entre comillas de antes: un ( o un ; dentro de un mensaje anterior
        # (--title "fix(x): …", -m "a; b") no corta el comando.
        # Una ruta entre comillas que termina en git o gh ("C:\Program Files\Git\cmd\git.exe") se lee como git; las
        # demás cadenas se vacían.
        # Un solo recorrido con $quoted: solo una cadena completa que termina en git o gh se lee como git, y las demás se
        # vacían. Así el reemplazo no puede empezar en una comilla de cierre y comerse un separador de afuera.
        $prefix = [regex]::Replace($command.Substring(0, $m.Index), $quoted, { param($q) if ($q.Value -match '^["''][^\n]*[/\\](?i:git|gh)(?:\.exe)?["'']$') { 'git' } else { '""' } })
        # Se corta al abrir y al cerrar una sustitución, una condición o un bloque: ( ) { }, y en \r (PowerShell lo toma
        # como fin de sentencia). Si el comando de la
        # opción no es inequívocamente git o gh, el texto no se tapa y se revisa.
        $segment = ($prefix -split '[;&|\r\n`(){}]')[-1]
        # Gramática positiva del comando: el subcomando (la primera palabra que no es opción después de git o gh) tiene
        # que ser uno que solo guarda el texto: git commit, tag, merge, stash o notes; gh pr, issue o release. Con
        # bash -c -m "…", git submodule foreach o git bisect run, la cadena se ejecuta: no se tapa.
        # El valor de una opción no puede ser una redirección (< o >): bash la lee aparte y se come la palabra siguiente.
        # -c, -C y las opciones globales con valor (--namespace, --git-dir, --work-tree, --config-env…) siempre lo
        # llevan: sin él, la clave o el valor (commit.x, commit) contaría como subcomando.
        # Gramática positiva de las opciones globales: solo las conocidas, cada una con su aridad. Una desconocida no se
        # adivina: el subcomando no se reconoce y el mensaje no se tapa (falla cerrado).
        $gitOpts = '(?:\s+(?:-[Cc]\s+[^\s<>]+|--(?:namespace|git-dir|work-tree|config-env|super-prefix|shallow-file|attr-source|list-cmds)(?:=[^\s<>]*|\s+[^\s<>]+)|--(?:exec-path|html-path|man-path|info-path)(?:=[^\s<>]*)?(?=\s)|(?:-p|--paginate|-P|--no-pager|--no-replace-objects|--no-lazy-fetch|--no-optional-locks|--no-advice|--bare|--literal-pathspecs|--glob-pathspecs|--noglob-pathspecs|--icase-pathspecs)(?=\s)))*'
        $known = $lead + '(?:git(?:\.exe)?[''"]?' + $gitOpts + '\s+(?:commit|tag|merge|stash|notes)|gh(?:\.exe)?[''"]?\s+(?:pr|issue|release))\b'
        if ($segment -notmatch $known) { return $m.Value }
        if ($m.Groups['o'].Value -cmatch '^-[asvq]+m$' -and $segment -notmatch ($lead + 'git(?:\.exe)?[''"]?' + $gitOpts + '\s+(?:commit|tag|merge|stash)\b')) { return $m.Value }
        # Si la etiqueta aparece en el cuerpo del heredoc (una continuación \ unida antes de la guarda pudo pegar el cierre
        # real a la línea anterior), no se sabe dónde termina: no se tapa.
        if ($m.Groups['q'].Success -and [regex]::Matches($v.Value, '(?m)(?:^|\s)' + [regex]::Escape($m.Groups['t'].Value) + '(?:\s|$)').Count -gt 1) { return $m.Value }
        # Tampoco si otra línea del cuerpo empieza con la etiqueta, aunque la siga otra cosa: dentro de $(…), bash acepta
        # EOF) como cierre.
        if ($m.Groups['q'].Success -and [regex]::Matches($v.Value, '(?m)^\t*' + [regex]::Escape($m.Groups['t'].Value)).Count -gt 1) { return $m.Value }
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
    # Un cd en cualquier otra posición cambia el repositorio a mitad del comando, y su destino no se puede demostrar:
    # se bloquea. No se depende de la palabra que lo antecede (separadores, then, if, el brazo de un case, command,
    # builtin, time, una asignación…), porque esa lista nunca queda completa. Cuenta como cd la palabra suelta: no
    # dentro de una ruta (src/cd/), ni como parte de otra (cdk, foo-cd), ni dentro de un mensaje, que ya está tapado.
    # Después del cd, también . y \ (cd.. y cd\ de PowerShell) y ( (Set-Location('<ruta>') de PowerShell). Pegado a un =, el cd solo es texto en bash (FOO=cd
    # asigna la palabra); en PowerShell se ejecuta ($null=cd <ruta>), así que ahí el = no lo descarta.
    # En bash, \cd, "cd" y 'cd' saltan un alias y ejecutan el cd, así que ahí \ no lo descarta. Después del cd
    # también cuentan una redirección pegada (cd>/dev/null), una comilla de cierre, cd.. y cd\; un archivo como
    # cd.log no.
    # Tampoco después de % @ + , (el marcador %cd de --format es la fecha del committer).
    $before = if ($script:tool -eq 'PowerShell') { '(?<![\w./\\:%@+,-])' } else { '(?<![\w./:=%@+,-])' }
    $after = '(?=\s|$|[;&|()<>\\"'']|\.\.|\.[\\/]|\.(?:\s|$))'
    if ($rest -match ($before + '(?:cd|chdir|pushd|popd|Set-Location|Push-Location|Pop-Location|sl)' + $after)) { return $null }
    # En PowerShell, el cmdlet calificado por su módulo (Microsoft.PowerShell.Management\Set-Location) salta un alias.
    if ($script:tool -eq 'PowerShell' -and $command -match ('(?<![\w./\\:-])[\w.]+\\(?:Set-Location|Push-Location|Pop-Location)' + $after)) { return $null }
    # env -C <ruta> / env --chdir=<ruta> (GNU) también corre el comando en otro directorio.
    if ($rest -match '\benv\b[^;&|\n]*\s(?:-C|--chdir)\b') { return $null }
    $roots = @()
    $usesBase = $false
    # Solo las opciones globales, antes del subcomando: commit -C <commit> es otra cosa.
    # git puede ir con su ruta (/usr/bin/git, "C:\Program Files\Git\cmd\git.exe") o como git.exe.
    $globalOpts = "(?:\s+(?:-C\s*(?:$pathToken)|-c\s*(?:$pathToken)|--?[A-Za-z][^\s;&|]*))*"
    $gitCmd = '(?<![\w./\\:-])(?:"[^"\n]*[/\\]|''[^''\n]*[/\\]|[\w./\\:~-]*[/\\])?(?i:git(?:\.exe)?)[''"]?(?![\w.-])'
    # El nombre no distingue mayúsculas (Git, GIT.EXE resuelven a git.exe en Windows); -C y -c sí.
    foreach ($m in [regex]::Matches($command, "$gitCmd(?<opts>$globalOpts)")) {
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

$ProtectedPathPattern = '(^|/)\.github/workflows/|(^|/)\.claude/|(^|/)\.githooks/|(^|/)CLAUDE\.md$|(^|/)\.mcp\.json$|(^|/)CODEOWNERS$'
$ProtectedInCommandPattern = '\.github[\\/]workflows|\.github[\\/]?([\s''";&|)]|$)|\.claude/|\.claude\\|\.githooks|CLAUDE\.md|\.mcp\.json|CODEOWNERS'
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
    # (?<!<) descarta los here-strings (<<<); la comilla de cierre tiene que terminar la palabra (<<'EOF'X cierra en EOFX).
    $pattern = '(?ms)^(?<!\\\r?\n)(?<head>[^\n]*(?<!<)<<-?\s*(?<q>[''"])(?<tag>[^\s''"<>|;&()\\]+)\k<q>(?=[\s;&|<>]|$)[^\n]*)\n.*?^\t*\k<tag>$'
    return [regex]::Replace($command, $pattern, {
        param($m)
        $head = $m.Groups['head'].Value
        $plainWrite = $head -match '^\s*(cat\b[^|;&`$()]*>|tee\b)[^|;&`$()]*$'
        # Con \ al final de la cabecera, bash une la línea siguiente al comando y el cuerpo empieza después: no se quita.
        # Tampoco si la línea anterior termina en \ (el lookbehind del patrón): cat sería argumento de otro comando.
        # Tampoco con otro << en la cabecera (bash lee antes el cuerpo del primero), ni si antes de la cabecera queda
        # algo que la meta en una cadena o en otro cuerpo: comilla doble, acento grave, $(, un << anterior o una comilla
        # simple sin cerrar (con \' o $' antes no se sabe cuáles cierran: tampoco). Lo de antes tiene que pasar la
        # misma lista blanca que el texto antes de un mensaje, sin paréntesis ni llaves (un (( abierto es una expresión
        # aritmética): un #, un acento grave, un $( o una comilla doble no. Con un \r en el comando (CRLF), bash cierra
        # en EOF\r y la guarda no sabría dónde: no se quita ningún cuerpo.
        $prefix = $command.Substring(0, $m.Index)
        $oneHeredoc = [regex]::Matches($head, '(?<!<)<<(?!<)').Count -eq 1
        # Fuera de la etiqueta, la cabecera no puede llevar comillas: una abierta lleva el comando a la línea siguiente.
        $noQuotes = ($head -replace "<<-?\s*['`"][^'`"]+['`"]", '') -notmatch "['`"]"

        if ($plainWrite -and $oneHeredoc -and $noQuotes -and $head -notmatch '\\\s*$' -and ($prefix -replace '\$\w+', '') -match '^[\w\s.,:/=+@%;&|''<>\\-]*$' -and -not $command.Contains("`r") -and $prefix -notmatch '\$''|\\''|(?<!<)<<(?!<)' -and ($prefix -replace "'[^']*'", '') -notmatch "'") { return $head }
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
        # En bash solo \ + LF es continuación: \ + CRLF escapa el \r y el LF termina el comando. En PowerShell, \ es un
        # carácter literal y la continuación es el acento grave.
        $command = Remove-HeredocBodies ([string]$event.tool_input.command)
        if ($tool -eq 'PowerShell') { $command = $command -replace '`\r?\n', ' ' } else { $command = $command -replace '\\\n', ' ' }
        $reason = Test-GitHooks $command $dir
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
