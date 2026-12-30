# Pruebas de la guarda de la fábrica (.claude/hooks/guard.ps1). Los hooks de git se prueban en githooks.Tests.ps1.
# Cada caso envía un evento PreToolUse por stdin y comprueba el código de salida: 2 bloquea, 0 permite.
# Uso: pwsh -NoProfile -File tests/hooks/guard.Tests.ps1. Sale con 1 si algún caso falla.
# Los secretos de prueba se arman en tiempo de ejecución para que este archivo no contenga ninguno.

$ErrorActionPreference = 'Stop'
$guard = Join-Path $PSScriptRoot '../../.claude/hooks/guard.ps1' | Resolve-Path
$pwsh = (Get-Process -Id $PID).Path
$failures = 0
$count = 0

function New-Repo([string] $branch = 'feature') {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("guard-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $dir | Out-Null
    git -C $dir init -q -b $branch
    git -C $dir config user.email 'test@example.invalid'
    git -C $dir config user.name 'test'
    Set-Content (Join-Path $dir 'README.md') 'x'
    git -C $dir add README.md
    git -C $dir commit -q -m init
    return $dir
}

function Invoke-Guard([hashtable] $event, [string] $dir) {
    $event.cwd = $dir
    # El directorio del proyecto puede ser otro que el actual (por ejemplo, un worktree).
    $env:CLAUDE_PROJECT_DIR = if ($script:projectDir) { $script:projectDir } else { $dir }
    $json = $event | ConvertTo-Json -Depth 5 -Compress
    $script:lastOutput = ($json | & $pwsh -NoProfile -NonInteractive -File $guard 2>&1) -join "`n"
    return $LASTEXITCODE
}

function Assert-Guard([string] $name, [hashtable] $event, [string] $dir, [int] $expected, [string] $because) {
    $script:count++
    $actual = Invoke-Guard $event $dir
    # Un bloqueo tiene que venir de una regla, no del error interno que también sale con 2.
    $byRule = $actual -ne 2 -or $script:lastOutput -match 'Bloqueado por la guarda'
    # Con $because, el bloqueo tiene que venir de esa regla y no de otra (por ejemplo, «no resoluble»).
    if ($because -and $actual -eq 2 -and $script:lastOutput -notmatch $because) { $byRule = $false }
    if ($actual -eq $expected -and $byRule) { Write-Host "ok   $name" }
    else { $script:failures++; Write-Host "FAIL $name (esperado $expected, obtenido $actual) $script:lastOutput" }
}

function Bash([string] $command) { @{ tool_name = 'Bash'; tool_input = @{ command = $command } } }
function PowerShell([string] $command) { @{ tool_name = 'PowerShell'; tool_input = @{ command = $command } } }
function Edit([string] $path) { @{ tool_name = 'Edit'; tool_input = @{ file_path = $path; old_string = 'a'; new_string = 'b' } } }
function WriteFile([string] $path) { @{ tool_name = 'Write'; tool_input = @{ file_path = $path; content = 'x' } } }

$block = 2
$allow = 0

# Hooks de git: R1 (push a main) y R2 (secretos) los revisa git con .githooks; la guarda cuida que estén
# activos y que no se omitan. tests/hooks/githooks.Tests.ps1 prueba los hooks con commits y pushes reales.
$repo = New-Repo 'feature'
New-Item -ItemType Directory (Join-Path $repo '.githooks') | Out-Null
Set-Content (Join-Path $repo '.githooks/pre-commit') '#!/bin/sh'
Assert-Guard 'Hooks inactivos: se bloquea el commit' (Bash 'git commit -m x') $repo $block
Assert-Guard 'Hooks inactivos: se bloquea el push' (Bash 'git push origin feature') $repo $block
Assert-Guard 'Hooks inactivos: se permite activarlos' (Bash 'git config core.hooksPath .githooks') $repo $allow
Assert-Guard 'Hooks inactivos: se permite git status' (Bash 'git status') $repo $allow
git -C $repo config core.hooksPath .githooks
Assert-Guard 'Hooks activos: se permite el commit' (Bash 'git add . && git commit -m x') $repo $allow
Assert-Guard 'Hooks activos: se permite el push' (Bash 'git push -u origin HEAD') $repo $allow
Assert-Guard 'Commit con --no-verify'          (Bash 'git commit --no-verify -m x') $repo $block
Assert-Guard 'Commit con -n'                   (Bash 'git commit -nm x') $repo $block
Assert-Guard 'Commit con -n y mensaje pegado'  (Bash 'git commit -nm"wip"') $repo $block
Assert-Guard 'Commit con -an y mensaje pegado' (Bash "git commit -anm'arreglo 2'") $repo $block
Assert-Guard 'Commit con mensaje pegado que contiene n' (Bash 'git commit -mfoon') $repo $allow
Assert-Guard 'Push con --no-verify'            (Bash 'git push --no-verify origin feature') $repo $block
Assert-Guard 'am con -n'                       (Bash 'git am -n 0001-x.patch') $repo $block
Assert-Guard 'am con -n combinado'             (Bash 'git am -3n 0001-x.patch') $repo $block
Assert-Guard 'am con -C y -n'                  (Bash "git -C `"$repo`" am -n 0001-x.patch") $repo $block
Assert-Guard 'am sin -n'                       (Bash 'git am -3 0001-x.patch') $repo $allow
Assert-Guard 'am con --no-ver (prefijo de --no-verify)' (Bash 'git am --no-ver 0001-x.patch') $repo $block
Assert-Guard 'am con --no-v'                   (Bash 'git am --no-v 0001-x.patch') $repo $block
Assert-Guard 'am -n con --no-pager antes'      (Bash 'git --no-pager am -n 0001-x.patch') $repo $block
Assert-Guard 'am -n con -P antes'              (Bash 'git -P am -n 0001-x.patch') $repo $block
Assert-Guard 'am -n con git.exe'               (Bash 'git.exe am -n 0001-x.patch') $repo $block
Assert-Guard 'am -n con git en una ruta entre comillas' (Bash '"/c/Program Files/Git/cmd/git.exe" am -n 0001-x.patch') $repo $block
Assert-Guard 'am -n con --git-dir y el valor separado' (Bash 'git --git-dir .git am -n 0001-x.patch') $repo $block
Assert-Guard 'am -n con --work-tree y el valor separado' (Bash 'git --work-tree . am -n 0001-x.patch') $repo $block
Assert-Guard 'am -n con --attr-source y el valor separado' (Bash 'git --attr-source HEAD am -n 0001-x.patch') $repo $block
Assert-Guard 'am -n con --config-env y el valor separado' (Bash 'git --config-env user.name=HOME am -n 0001-x.patch') $repo $block
Assert-Guard 'am -n con --shallow-file y el valor separado' (Bash 'git --shallow-file /tmp/s am -n 0001-x.patch') $repo $block
# Una opción global desconocida con el valor separado no corta la lectura: se prueba con y sin valor (falla cerrado).
Assert-Guard 'am -n con una opción global desconocida y su valor' (Bash 'git --opcion-futura valor am -n 0001-x.patch') $repo $block
Assert-Guard 'am sin -n con una opción global desconocida y su valor' (Bash 'git --opcion-futura valor am -3 0001-x.patch') $repo $allow
Assert-Guard 'log con -P y am -n en el patrón no es am -n' (Bash 'git -P log --grep am -n 3') $repo $allow
Assert-Guard 'am -n con --no-pager antes sigue bloqueado' (Bash 'git --no-pager am -n 0001-x.patch') $repo $block
Assert-Guard 'am sin -n con --git-dir y el valor separado' (Bash 'git --git-dir .git am -3 0001-x.patch') $repo $allow
Assert-Guard 'PowerShell: am -n con git en una ruta entre comillas' (PowerShell '& "C:\Program Files\Git\cmd\git.exe" am -n 0001-x.patch') $repo $block
Assert-Guard 'am con --3way (no es --no-verify)' (Bash 'git am --3way 0001-x.patch') $repo $allow
Assert-Guard 'log con am en el autor y -n'     (Bash 'git log --author=am -n 5') $repo $allow
Assert-Guard 'Commit con --no-verify abreviado' (Bash 'git commit --no-veri -m x') $repo $block
Assert-Guard 'core.hooksPath por -c'           (Bash 'git -c core.hooksPath=/dev/null commit -m x') $repo $block
Assert-Guard 'Quitar core.hooksPath'           (Bash 'git config --unset core.hooksPath') $repo $block
Assert-Guard 'core.hooksPath en mayúsculas'    (Bash 'git config CORE.HOOKSPATH /tmp/x') $repo $block
Assert-Guard 'Configuración de git por variables' (Bash 'GIT_CONFIG_PARAMETERS="x" git commit -m x') $repo $block
$plainRepo = New-Repo 'feature'
Assert-Guard 'Repositorio sin .githooks: se permite el commit' (Bash 'git commit -m x') $plainRepo $allow
# Worktree: el estado de los hooks se lee del directorio actual, no del proyecto.
$hooked = New-Repo 'feature'
New-Item -ItemType Directory (Join-Path $hooked '.githooks') | Out-Null
Set-Content (Join-Path $hooked '.githooks/pre-commit') '#!/bin/sh'
$script:projectDir = $plainRepo
Assert-Guard 'Hooks inactivos en el directorio actual distinto del proyecto' (Bash 'git commit -m x') $hooked $block
$script:projectDir = $null
# El repositorio del commit o push se toma de cada git -C <ruta> o de un cd <ruta> && al inicio. Los casos que
# bloquean comprueban el motivo: «hooks inactivos» y «no resoluble» no se confunden. Cada caso que bloquea
# hacia $hooked tiene su par que permite hacia $repo, que solo pasa si la ruta se analiza bien.
$inactive = 'hooks de git inactivos'
$unresolved = 'no se pudo resolver'
Assert-Guard 'git -C hacia un repositorio con los hooks inactivos' (Bash "git -C '$hooked' commit -m x") $repo $block $inactive
Assert-Guard 'git -C hacia un repositorio con los hooks activos' (Bash "git -C '$repo' commit -m x") $hooked $allow
Assert-Guard 'git -C sin comillas y con otra opción global' (Bash "git --no-pager -C $hooked push origin feature") $repo $block $inactive
Assert-Guard 'git -C sin comillas y con otra opción global, hooks activos' (Bash "git --no-pager -C $repo push origin feature") $hooked $allow
Assert-Guard 'cd al inicio con comillas dobles, hooks inactivos' (Bash "cd `"$hooked`" && git commit -m x") $repo $block $inactive
Assert-Guard 'cd al inicio con comillas dobles, hooks activos' (Bash "cd `"$repo`" && git commit -m x") $hooked $allow
Assert-Guard 'cd al inicio con comillas simples, hooks activos' (Bash "cd '$repo' && git add . && git commit -m x") $hooked $allow
Assert-Guard 'git -C relativo hacia los hooks inactivos' (Bash "git -C ../$(Split-Path $hooked -Leaf) commit -m x") $repo $block $inactive
Assert-Guard 'git -C relativo hacia los hooks activos' (Bash "git -C ../$(Split-Path $repo -Leaf) commit -m x") $hooked $allow
# Una ruta de red (//servidor/recurso) en git -C o cd no se resuelve: RH se detiene con «no se pudo resolver» sin
# consultarla. En Linux, //tmp/x es la misma carpeta que /tmp/x: si la guarda resolviera el cd, $repo (hooks activos)
# se permitiría; que se bloquee prueba que no tocó el sistema de archivos. (git -C //tmp/x ya se bloqueaba por otra
# causa después de resolverla, así que ese caso solo fija el motivo.) En Windows se usa un host .invalid.
$netRepo = if ($IsWindows) { '//servidor.invalid/recurso/repo' } else { '/' + ($repo -replace '\\', '/') }
Assert-Guard 'RH git -C con una ruta de red'   (Bash "git -C $netRepo commit -m x") $repo $block $unresolved
Assert-Guard 'RH cd a una ruta de red'         (Bash "cd $netRepo && git commit -m x") $repo $block $unresolved
Assert-Guard 'RH git -C con dos barras sin recurso' (Bash 'git -C //servidor commit -m x') $repo $block $unresolved
Assert-Guard 'RH git -C con la ruta local equivalente' (Bash "git -C `"$repo`" commit -m x") $repo $allow
Assert-Guard 'git -C de otra invocación no cambia la raíz del commit' (Bash "git -C '$repo' status && git commit -m x") $hooked $block $inactive
Assert-Guard 'git invocado por su ruta' (Bash "`"$((Get-Command git).Source)`" -C '$hooked' commit -m x") $repo $block $inactive
Assert-Guard 'git invocado por su ruta, hooks activos' (Bash "`"$((Get-Command git).Source)`" -C '$repo' commit -m x") $hooked $allow
Assert-Guard 'git.exe con -C' (Bash "git.exe -C '$hooked' push origin feature") $repo $block $inactive
Assert-Guard 'git -C con una ruta en variable no se resuelve' (Bash 'git -C "$REPO" commit -m x') $repo $block $unresolved
Assert-Guard 'git -C con una ruta que no existe' (Bash 'git -C /no/existe/repo push origin feature') $repo $block $unresolved
Assert-Guard 'cd al inicio con una ruta en variable no se resuelve' (Bash 'cd $(mktemp -d) && git commit -m x') $repo $block $unresolved
Assert-Guard 'commit -C <commit> no es la opción global -C' (Bash 'git commit -C HEAD') $repo $allow
# Un cd que no va al inicio cambia el repositorio a mitad del comando: no se sigue y se bloquea.
# El costo conocido: un «&& cd ..» después del commit también se bloquea.
Assert-Guard 'cd a mitad del comando'          (Bash "git status && cd '$repo' && git push origin HEAD") $hooked $block $unresolved
Assert-Guard 'segundo cd en el comando'        (Bash "cd '$repo' && git commit -m x && cd '$hooked' && git push") $repo $block $unresolved
Assert-Guard 'cd en otra línea'                (Bash "git status`ncd '$repo'`ngit push origin HEAD") $hooked $block $unresolved
Assert-Guard 'cd dentro de un subshell'        (Bash "(cd '$repo' && git push origin HEAD)") $hooked $block $unresolved
Assert-Guard 'pushd a mitad del comando'       (Bash "git status; pushd '$repo' && git push origin HEAD") $hooked $block $unresolved
Assert-Guard 'cd sin commit ni push no se revisa' (Bash "git status && cd '$hooked' && ls") $repo $allow
# En Windows, Git Bash escribe las rutas como /c/...; tienen que resolverse igual que C:/...
if ($IsWindows) {
    $msys = { param($p) '/' + $p.Substring(0, 1).ToLower() + ($p.Substring(2) -replace '\\', '/') }
    Assert-Guard 'ruta MSYS hacia los hooks activos' (Bash "git -C $(& $msys $repo) commit -m x") $hooked $allow
    Assert-Guard 'ruta MSYS hacia los hooks inactivos' (Bash "cd $(& $msys $hooked) && git commit -m x") $repo $block $inactive
}
# Un cd tras una palabra reservada, una llave o un acento grave también cambia el repositorio; env -C igual.
Assert-Guard 'cd después de then'              (Bash "if [ -d '$repo' ]; then cd '$repo'; git commit -m x; fi") $hooked $block $unresolved
Assert-Guard 'cd después de do'                (Bash "for d in a; do cd '$repo'; git push origin HEAD; done") $hooked $block $unresolved
Assert-Guard 'cd después de else'              (Bash "if false; then true; else cd '$repo'; git push origin HEAD; fi") $hooked $block $unresolved
Assert-Guard 'cd dentro de llaves'             (Bash "{ cd '$repo'; git push origin HEAD; }") $hooked $block $unresolved
Assert-Guard 'cd dentro de acentos graves'     (Bash "x=``cd '$repo' && git push origin HEAD``") $hooked $block $unresolved
Assert-Guard 'env -C cambia el directorio'     (Bash "env -C '$repo' git push origin HEAD") $hooked $block $unresolved
Assert-Guard 'env --chdir cambia el directorio' (Bash "env --chdir='$repo' git commit -m x") $hooked $block $unresolved
Assert-Guard 'palabras reservadas sin cd no bloquean' (Bash "if true; then git -C '$repo' commit -m x; fi") $hooked $allow
# Un cd justo después de una comilla (bash -c "cd ...", sh -c 'cd ...', pwsh -c "Set-Location ...").
Assert-Guard 'cd dentro de bash -c'            (Bash "bash -c `"cd '$repo' && git push origin HEAD`"") $hooked $block $unresolved
Assert-Guard 'cd dentro de sh -c con comillas simples' (Bash "sh -c 'cd $repo; git commit -m y'") $hooked $block $unresolved
Assert-Guard 'Set-Location dentro de pwsh -c'  (Bash "pwsh -c `"Set-Location '$repo'; git push origin HEAD`"") $hooked $block $unresolved
# El nombre de git no distingue mayúsculas (Windows): Git, GIT.EXE.
Assert-Guard 'Git -C con mayúscula'            (Bash "Git -C '$hooked' push origin feature") $repo $block $inactive
Assert-Guard 'GIT.EXE -C en mayúsculas'        (Bash "GIT.EXE -C '$hooked' commit -m x") $repo $block $inactive
Assert-Guard 'Git -C con mayúscula, hooks activos' (Bash "Git -C '$repo' push origin feature") $hooked $allow
# Con la herramienta PowerShell, \ no escapa: "C:\repo\" es una cadena completa y lo que sigue se revisa.
Assert-Guard 'PowerShell: mensaje que termina en \ no tapa el git -C que sigue' (PowerShell "git commit -m `"Corrige la ruta C:\repo\`" ; git -C `"$hooked`" push origin feature") $repo $block $inactive
Assert-Guard 'PowerShell: mensaje que termina en \, hooks activos' (PowerShell "git -C `"$repo`" commit -m `"Corrige la ruta C:\repo\`" ; git -C `"$repo`" push origin feature") $hooked $allow
Assert-Guard 'PowerShell: git -C mencionado en el mensaje' (PowerShell 'git commit -m "usa git -C <ruta> y ``"comillas``""') $repo $allow
# Lo tapado de un mensaje termina en su comilla de cierre: lo que sigue sí se revisa.
Assert-Guard 'git -C real después de un -m entre comillas' (Bash "git commit -m `"x`" && git -C `"$hooked`" push origin feature") $repo $block $inactive
Assert-Guard 'git -C real después de --title y --body' (Bash "gh pr create --title `"a`" --body `"b`" && git -C `"$hooked`" push origin feature") $repo $block $inactive
Assert-Guard 'git -C real después de un -m, hooks activos' (Bash "git -C `"$repo`" commit -m `"x`" && git -C `"$repo`" push origin feature") $hooked $allow
# Mencionar git -C en el texto de un mensaje no es invocarlo; dentro de bash -c, sí.
Assert-Guard 'git -C mencionado en el mensaje de un commit' (Bash 'git commit -m "la raíz se toma de git -C <ruta>"') $repo $allow
Assert-Guard 'git -C mencionado en un heredoc dentro de -m' (Bash "git commit -m `"`$(cat <<'EOF'`nla raíz se toma de cada ``git -C <ruta>```nEOF`n)`"") $repo $allow
Assert-Guard 'heredoc dentro de -m con comillas dobles adentro' (Bash "git commit -m `"`$(cat <<'EOF'`nusa `"git -C <ruta>`" y cd <otra> && git push`nEOF`n)`"") $repo $allow
Assert-Guard 'git -C mencionado en el cuerpo de un PR' (Bash "gh pr create --title x --body 'el commit usa git -C <ruta>'") $repo $allow
# Lo que bash expande dentro de un mensaje entre comillas dobles sí se ejecuta: no se tapa.
$otherHooked = Split-Path $hooked -Leaf
Assert-Guard 'commit en otro repo dentro de $(...) en --body' (Bash "gh pr comment 1 --body `"`$(git -C ../$otherHooked commit -am x)`"") $repo $block $inactive
# Un heredoc con la etiqueta sin comillas, o una $(...) después del heredoc, también se ejecuta: no se tapa.
Assert-Guard 'heredoc sin comillas con git -C en -m' (Bash "git commit -m `"`$(cat <<EOF`nx `$(git -C ../$otherHooked commit -am y)`nEOF`n)`"") $repo $block $inactive
Assert-Guard '$(...) después de un heredoc con comillas en -m' (Bash "git commit -m `"`$(cat <<'EOF'`nx`nEOF`n)`$(git -C ../$otherHooked commit -am y)`"") $repo $block $inactive
Assert-Guard 'heredoc con comillas en -m sigue tapado' (Bash "git commit -m `"`$(cat <<'EOF'`nusa git -C <ruta> commit`nEOF`n)`"") $repo $allow
Assert-Guard 'heredoc con la etiqueta de cierre repetida en -m' (Bash "git commit -m `"`$(cat <<'EOF'`nx`nEOF`ngit -C ../$otherHooked commit -am y`nEOF`n)`"") $repo $block $inactive
Assert-Guard 'heredoc con la etiqueta como primera línea en -m' (Bash "git commit -m `"`$(cat <<'EOF'`nEOF`ngit -C ../$otherHooked commit -am y`nEOF`n)`"") $repo $block $inactive
# Lo que sigue a la etiqueta en la línea del heredoc es un comando que bash ejecuta: no se tapa.
Assert-Guard 'heredoc con un comando después de la etiqueta en -m' (Bash "git commit -m `"`$(cat <<'EOF'; git -C ../$otherHooked commit -qam y`nmsg`nEOF`n)`"") $repo $block $inactive
Assert-Guard 'heredoc pasado a sh en -m'       (Bash "git commit -m `"`$(cat <<'EOF' | sh`ngit -C ../$otherHooked commit -qam y`nEOF`n)`"") $repo $block $inactive
Assert-Guard 'heredoc con espacios después de la etiqueta sigue tapado' (Bash "git commit -m `"`$(cat <<'EOF'   `nusa git -C <ruta> commit`nEOF`n)`"") $repo $allow
Assert-Guard 'cd y commit dentro de $(...) en -m'  (Bash "git commit -m `"`$(cd ../$otherHooked && git commit -am x)`"") $repo $block
Assert-Guard 'commit en otro repo con acento grave en --body' (Bash "gh pr comment 1 --body `"``git -C ../$otherHooked commit -am x```"") $repo $block $inactive
Assert-Guard 'PowerShell: commit en otro repo dentro de $(...) en -m' (PowerShell "git commit -m `"`$(git -C ../$otherHooked commit -am x)`"") $repo $block $inactive
Assert-Guard 'git -C mencionado entre comillas simples con $(...)' (Bash "gh pr create --title x --body 'usa `$(git -C <ruta> commit)'") $repo $allow
Assert-Guard 'git -C dentro de bash -c sí se revisa' (Bash "bash -c `"git -C '$hooked' commit -m x`"") $repo $block $inactive
Assert-Guard 'git -C dentro de bash -c hacia los hooks activos' (Bash "bash -c `"git -C '$repo' commit -m x`"") $hooked $allow
# Una cadena que termina en -m o --body no abre un mensaje: su comilla de cierre no debe tapar lo que sigue.
Assert-Guard 'cadena que termina en -m no tapa el git -C que sigue' (Bash "git config alias.ci `"commit -m`" && git -C '$hooked' commit -m `"x`"") $repo $block $inactive
Assert-Guard 'cadena que termina en -m, hooks activos' (Bash "git -C '$repo' config alias.ci `"commit -m`" && git -C '$repo' commit -m `"x`"") $hooked $allow
Assert-Guard 'cadena que termina en --body no tapa el git -C que sigue' (Bash "echo 'usa --body' && git -C '$hooked' push origin feature && echo 'fin'") $repo $block $inactive
Assert-Guard 'PowerShell: cadena que termina en -m no tapa el git -C que sigue' (PowerShell "git config alias.ci `"commit -m`" ; git -C `"$hooked`" commit -m `"x`"") $repo $block $inactive

# am, merge y pull también crean commits: R2 corre en pre-applypatch y pre-merge-commit, que necesitan los hooks activos.
Assert-Guard 'git am con los hooks inactivos'  (Bash "git -C '$hooked' am 0001-x.patch") $repo $block $inactive
Assert-Guard 'git am con los hooks activos'    (Bash "git -C '$repo' am 0001-x.patch") $hooked $allow
# RH lee el -C con la misma gramática: una opción con el valor separado antes del -C no lo esconde.
Assert-Guard 'RH -C después de una opción con valor separado' (Bash "git --namespace x -C '$hooked' commit -m x") $repo $block $inactive
Assert-Guard 'RH -C después de --attr-source con valor' (Bash "git --attr-source HEAD -C '$hooked' push origin HEAD") $repo $block $inactive
Assert-Guard 'RH -C hacia hooks activos después de una opción con valor' (Bash "git --namespace x -C '$repo' commit -m x") $hooked $allow
# --git-dir y --work-tree cambian el repositorio donde se confirma: RH revisa ese repositorio, y bloquea si no se
# resuelve o si apuntan a repositorios distintos.
Assert-Guard 'RH commit con --git-dir y --work-tree' (Bash "git --git-dir '$hooked/.git' --work-tree '$hooked' commit -m x") $repo $block $inactive
Assert-Guard 'RH push con --git-dir=' (Bash "git --git-dir='$hooked/.git' push origin HEAD") $repo $block $inactive
Assert-Guard 'RH commit con --git-dir y --work-tree de repositorios distintos' (Bash "git --git-dir '$repo/.git' --work-tree '$hooked' commit -m x") $repo $block $unresolved
Assert-Guard 'RH commit con --git-dir y --work-tree hacia hooks activos' (Bash "git --git-dir '$repo/.git' --work-tree '$repo' commit -m x") $hooked $allow
# Con solo --work-tree, git busca el repositorio desde el directorio actual: se revisan los hooks de ese repositorio.
Assert-Guard 'RH solo --work-tree desde hooks inactivos' (Bash "git --work-tree '$repo' commit -m x") $hooked $block $inactive
Assert-Guard 'RH solo --work-tree desde hooks activos' (Bash "git --work-tree '$hooked' commit -m x") $repo $allow
# Una opción global conocida sin valor (--no-pager, -P) no toma el subcomando como valor: commit -C <commit> no es -C <ruta>.
Assert-Guard 'RH --no-pager commit -C HEAD con los hooks activos' (Bash 'git --no-pager commit -C HEAD --amend') $repo $allow
Assert-Guard 'RH -P commit -C HEAD con los hooks activos' (Bash 'git -P commit -C HEAD --amend') $repo $allow
Assert-Guard 'RH log con --git-dir no confirma' (Bash "git --git-dir '$hooked/.git' log -1") $repo $allow
Assert-Guard 'git merge --no-ff con los hooks inactivos' (Bash "git -C '$hooked' merge --no-ff otra") $repo $block $inactive
Assert-Guard 'git merge --no-ff con los hooks activos' (Bash "git -C '$repo' merge --no-ff otra") $hooked $allow
Assert-Guard 'git pull con los hooks inactivos' (Bash 'git pull origin main') $hooked $block $inactive
Assert-Guard 'git pull con los hooks activos'  (Bash 'git pull origin main') $repo $allow

# R3 · configuración y checks del repositorio
Assert-Guard 'R3 gh pr merge --admin'          (Bash 'gh pr merge 5 --squash --admin') $repo $block
Assert-Guard 'R3 borrar un ruleset'            (Bash 'gh api -X DELETE repos/o/r/rulesets/7') $repo $block
Assert-Guard 'R3 cambiar la protección de rama' (Bash 'gh api -X PUT repos/o/r/branches/main/protection --input p.json') $repo $block
Assert-Guard 'R3 publicar un commit status'    (Bash 'gh api repos/o/r/statuses/abc -f state=success -f context=claude-review') $repo $block
Assert-Guard 'R3 crear un check run'           (Bash 'gh api repos/o/r/check-runs -F name=claude-review -F head_sha=abc') $repo $block
Assert-Guard 'R3 agregar un colaborador'       (Bash 'gh api -X PUT repos/o/r/collaborators/alguien') $repo $block
Assert-Guard 'R3 leer check runs'              (Bash 'gh api repos/o/r/commits/abc/check-runs') $repo $allow
Assert-Guard 'R3 leer rulesets'                (Bash 'gh api repos/o/r/rulesets') $repo $allow
Assert-Guard 'R3 --method=DELETE sobre la protección' (Bash 'gh api --method=DELETE repos/o/r/branches/main/protection') $repo $block
Assert-Guard 'R3 -XDELETE sobre un ruleset'    (Bash 'gh api -XDELETE repos/o/r/rulesets/7') $repo $block
Assert-Guard 'R3 mutación GraphQL de protección' (Bash "gh api graphql -f query='mutation { deleteBranchProtectionRule(input:{branchProtectionRuleId:\`"x\`"}) { clientMutationId } }'") $repo $block
Assert-Guard 'R3 consulta GraphQL'             (Bash "gh api graphql -f query='query { viewer { login } }'") $repo $allow
Assert-Guard 'R3 mutación para marcar el PR como listo' (Bash "gh api graphql -f query='mutation(`$id: ID!) { markPullRequestReadyForReview(input: {pullRequestId: `$id}) { pullRequest { isDraft } } }' -f id=x") $repo $allow
Assert-Guard 'R3 mutación para resolver un hilo'  (Bash "gh api graphql -f query='mutation(`$id: ID!) { resolveReviewThread(input: {threadId: `$id}) { thread { isResolved } } }' -f id=x") $repo $allow
Assert-Guard 'R3 crear un webhook'             (Bash 'gh api repos/o/r/hooks -f name=web') $repo $block
Assert-Guard 'R3 escribir check-suites'        (Bash 'gh api -X PATCH repos/o/r/check-suites/preferences --input p.json') $repo $block
Assert-Guard 'R3 solo --input'                 (Bash 'gh api repos/o/r/rulesets --input r.json') $repo $block
Assert-Guard 'R3 --raw-field'                  (Bash 'gh api repos/o/r/statuses/abc --raw-field state=success') $repo $block
Assert-Guard 'R3 escribir CODEOWNERS por la API' (Bash 'gh api -X PUT repos/o/r/contents/.github/CODEOWNERS -f message=x -f content=eA==') $repo $block
Assert-Guard 'R3 escribir código en main por la API' (Bash 'gh api -X PUT repos/o/r/contents/src/App.cs -f message=x -f content=eA==') $repo $block
Assert-Guard 'R3 escribir código en una rama por la API' (Bash 'gh api -X PUT repos/o/r/contents/src/App.cs -f message=x -f content=eA== -f branch=claude/t1') $repo $allow
Assert-Guard 'R3 CODEOWNERS por la API en una rama' (Bash 'gh api -X PUT repos/o/r/contents/.github/CODEOWNERS -f message=x -f content=eA== -f branch=claude/t1') $repo $block
Assert-Guard 'R3 mover main por git/refs'      (Bash 'gh api -X PATCH repos/o/r/git/refs/heads/main -f sha=abc') $repo $block
Assert-Guard 'R3 permisos de Actions'          (Bash 'gh api -X PUT repos/o/r/actions/permissions/workflow -f default_workflow_permissions=write') $repo $block
Assert-Guard 'R3 configuración del repositorio' (Bash 'gh api -X PATCH repos/o/r -f allow_auto_merge=true') $repo $block
Assert-Guard 'R3 gh repo edit'                 (Bash 'gh repo edit --default-branch dev') $repo $block
Assert-Guard 'R3 mutación updateRepository'    (Bash "gh api graphql -f query='mutation { updateRepository(input:{repositoryId:\`"x\`"}) { clientMutationId } }'") $repo $block
foreach ($mutation in @('createCommitOnBranch', 'mergeBranch', 'updateRef', 'updateRefs', 'createRef', 'deleteRef')) {
    Assert-Guard "R3 mutación $mutation" (Bash "gh api graphql -f query='mutation { $mutation(input:{}) { clientMutationId } }'") $repo $block
}
foreach ($mutation in @('updateTeamsRepository', 'createEnvironment', 'updateEnvironment', 'deleteEnvironment')) {
    Assert-Guard "R3 mutación $mutation" (Bash "gh api graphql -f query='mutation { $mutation(input:{}) { clientMutationId } }'") $repo $block
}
Assert-Guard 'R3 consulta GraphQL de entornos' (Bash "gh api graphql -f query='query { repository(owner:`"o`", name:`"r`") { environments(first:5) { totalCount } } }'") $repo $allow
Assert-Guard 'R3 mutación GraphQL con -H antes de graphql' (Bash "gh api -H `"X-Github-Next-Global-ID: 1`" graphql -f query='mutation { createCommitOnBranch(input:{}) { clientMutationId } }'") $repo $block
Assert-Guard 'R3 mutación GraphQL con --method antes de graphql' (Bash "gh api --method POST graphql -f query='mutation { updateRef(input:{}) { clientMutationId } }'") $repo $block
Assert-Guard 'R3 agregar una deploy key'      (Bash 'gh api repos/o/r/keys -f key=x -f title=x') $repo $block
Assert-Guard 'R3 permisos de un equipo'        (Bash 'gh api -X PUT orgs/o/teams/t/repos/o/r -f permission=admin') $repo $block
Assert-Guard 'R3 leer el repositorio'          (Bash 'gh api repos/o/r') $repo $allow
Assert-Guard 'R3 raíz del repositorio entre comillas' (Bash "gh api -X PATCH 'repos/o/r' -f default_branch=dev") $repo $block
Assert-Guard 'R3 borrar el repositorio con comillas dobles' (Bash 'gh api -X DELETE "repos/o/r"') $repo $block
Assert-Guard 'R3 raíz del repositorio como URL' (Bash 'gh api -X PATCH https://api.github.com/repos/o/r -f allow_auto_merge=true') $repo $block
Assert-Guard 'R3 gh secret set'               (Bash 'gh secret set X --body y') $repo $block
Assert-Guard 'R3 gh secret delete'            (Bash 'gh secret delete X') $repo $block
Assert-Guard 'R3 gh variable set'             (Bash 'gh variable set X --body y') $repo $block
Assert-Guard 'R3 gh repo deploy-key add'      (Bash 'gh repo deploy-key add k.pub --allow-write') $repo $block
Assert-Guard 'R3 gh workflow disable'         (Bash 'gh workflow disable "Claude Code Review"') $repo $block
Assert-Guard 'R3 gh secret list'              (Bash 'gh secret list') $repo $allow
Assert-Guard 'R3 branch=main entre comillas'   (Bash "gh api -X PUT repos/o/r/contents/src/App.cs -f message=x -f content=eA== -f branch='main'") $repo $block
Assert-Guard 'R3 branch=main entre comillas dobles' (Bash 'gh api -X PUT repos/o/r/contents/src/App.cs -f message=x -f content=eA== -f branch="main"') $repo $block
Assert-Guard 'R3 merge directo a main por la API' (Bash 'gh api repos/o/r/merges -f base=main -f head=feature') $repo $block
Assert-Guard 'R3 campo corto pegado -fclave=valor' (Bash 'gh api repos/o/r/statuses/abc -fstate=success -fcontext=ci') $repo $block
Assert-Guard 'R3 continuación de PowerShell'   (@{ tool_name = 'PowerShell'; tool_input = @{ command = "gh api ```n-X DELETE repos/o/r/rulesets/7" } }) $repo $block
Assert-Guard 'R3 continuación de bash'         (Bash "gh api \`n-X DELETE repos/o/r/rulesets/7") $repo $block
Assert-Guard 'R3 merge squash normal'          (Bash 'gh api -X PUT repos/o/r/pulls/5/merge -f merge_method=squash') $repo $allow

# Heredocs: su cuerpo es texto, salvo que se pase a un shell
Assert-Guard 'Heredoc a un archivo con texto que menciona --admin' (Bash "cat > body.md <<'EOF'`nNo usar gh pr merge 5 --admin.`nEOF`ngh api repos/o/r/pulls -F body=@body.md") $repo $allow
Assert-Guard 'Heredoc pasado a bash'           (Bash "bash <<'EOF'`ngh pr merge 5 --admin`nEOF") $repo $block
Assert-Guard 'Heredoc por tubería a bash'      (Bash "cat <<'EOF' | bash`ngh pr merge 5 --admin`nEOF") $repo $block
Assert-Guard 'Heredoc con tee y tubería a bash' (Bash "tee f <<'EOF' | bash`ngh pr merge 5 --admin`nEOF") $repo $block
Assert-Guard 'Heredoc en sustitución para sh -c' (Bash "sh -c `"`$(cat <<'EOF'`ngh pr merge 5 --admin`nEOF`n)`"") $repo $block
Assert-Guard 'Heredoc a cat con sustitución de proceso' (Bash "cat > >(bash) <<'EOF'`ngh pr merge 5 --admin`nEOF") $repo $block
Assert-Guard 'Heredoc con etiqueta con guion'  (Bash "cat > a.txt <<'EOF-X'`nEOF`ngh pr merge 5 --admin`nEOF-X") $repo $allow
Assert-Guard 'Heredoc con guion: lo que sigue se revisa' (Bash "cat > a.txt <<'EOF-X'`nhola`nEOF-X`ngh pr merge 5 --admin") $repo $block
Assert-Guard 'Heredoc sin comillas: el cuerpo se revisa' (Bash "cat > f <<EOF`n`$(gh pr merge 5 --admin)`nEOF") $repo $block
Assert-Guard 'Heredoc con texto pegado a la comilla' (Bash "cat > f <<'EOF'X`nhola`nEOFX`ngh pr merge 5 --admin`nEOF") $repo $block
Assert-Guard 'Here-string no es un heredoc'    (Bash "cat > f <<<'true'`ngh pr merge 5 --admin`ntrue") $repo $block
Assert-Guard 'Comando después de un heredoc'   (Bash "cat > a.txt <<'EOF'`nhola`nEOF`ngh pr merge 5 --admin") $repo $block
Assert-Guard 'Continuación dentro del cuerpo no esconde la línea de cierre' (Bash "cat > a.txt <<'EOF'`nhola \`nEOF`ngh pr merge 5 --admin`nEOF") $repo $block

# R4 · rutas protegidas, solo en proyectos de la fábrica
$plain = New-Repo
Assert-Guard 'R4 fuera de la fábrica: editar un workflow' (Edit (Join-Path $plain '.github/workflows/ci.yml')) $plain $allow
Assert-Guard 'R4 fuera de la fábrica: escribir un workflow por comando' (Bash 'echo x > .github/workflows/ci.yml') $plain $allow
$factory = New-Repo
New-Item -ItemType Directory (Join-Path $factory '.claude') | Out-Null
Set-Content (Join-Path $factory '.claude/fabrica.json') '{ "proyectoFabrica": true }'
Assert-Guard 'R4 editar un workflow'           (Edit (Join-Path $factory '.github/workflows/ci.yml')) $factory $block
Assert-Guard 'R4 editar .claude/settings.json' (Edit (Join-Path $factory '.claude/settings.json')) $factory $block
Assert-Guard 'R4 editar CLAUDE.md'             (Edit (Join-Path $factory 'CLAUDE.md')) $factory $block
Assert-Guard 'R4 editar CODEOWNERS'            (Edit (Join-Path $factory '.github/CODEOWNERS')) $factory $block
Assert-Guard 'R4 escribir .mcp.json'           (@{ tool_name = 'Write'; tool_input = @{ file_path = (Join-Path $factory '.mcp.json'); content = '{}' } }) $factory $block
Assert-Guard 'R4 editar código'                (Edit (Join-Path $factory 'src/App.cs')) $factory $allow
Assert-Guard 'R4 redirigir a un workflow'      (Bash 'echo x > .github/workflows/ci.yml') $factory $block
Assert-Guard 'R4 sed -i sobre CLAUDE.md'       (Bash "sed -i 's/a/b/' CLAUDE.md") $factory $block
Assert-Guard 'R4 borrar el marcador'           (Bash 'rm .claude/fabrica.json') $factory $block
Assert-Guard 'R4 borrar la carpeta .claude'      (Bash 'rm -rf .claude') $factory $block
Assert-Guard 'R4 mover la carpeta .claude'       (Bash 'mv .claude /tmp/x') $factory $block
Assert-Guard 'R4 listar .claude'                 (Bash 'ls .claude') $factory $allow
Assert-Guard 'R4 editar los hooks de git'      (Edit (Join-Path $factory '.githooks/pre-push')) $factory $block
Assert-Guard 'R4 leer un workflow'             (Bash 'cat .github/workflows/ci.yml') $factory $allow
Assert-Guard 'R4 python sobre CODEOWNERS'      (Bash "python3 -c `"open('CODEOWNERS','w').write('')`"") $factory $block
Assert-Guard 'R4 perl -pi sobre CLAUDE.md'     (Bash "perl -pi -e 's/a/b/' CLAUDE.md") $factory $block
Assert-Guard 'R4 node sobre .mcp.json'         (Bash "node -e `"require('fs').writeFileSync('.mcp.json','{}')`"") $factory $block
# La configuración de la revisión automática (PLAN-003 §5, condición 4): .github/claude-review.json, .github/scripts/ y
# los documentos de reglas que esa configuración lista.
New-Item -ItemType Directory (Join-Path $factory '.github') -Force | Out-Null
New-Item -ItemType Directory (Join-Path $factory 'docs') -Force | Out-Null
Set-Content (Join-Path $factory '.github/claude-review.json') '{ "rules": "docs/SPEC-001-v0.2.md (la línea base) y README.md." }'
Assert-Guard 'R4 editar .github/claude-review.json'  (Edit (Join-Path $factory '.github/claude-review.json')) $factory $block
Assert-Guard 'R4 editar un script de la revisión'    (Edit (Join-Path $factory '.github/scripts/claude-review-summary.sh')) $factory $block
Assert-Guard 'R4 editar un documento de reglas'      (Edit (Join-Path $factory 'docs/SPEC-001-v0.2.md')) $factory $block
Assert-Guard 'R4 editar README.md listado'           (Edit (Join-Path $factory 'README.md')) $factory $block
Assert-Guard 'R4 editar un documento no listado'     (Edit (Join-Path $factory 'docs/notas.md')) $factory $allow
Assert-Guard 'R4 sed -i sobre un script de la revisión' (Bash "sed -i 's/exit 1/exit 0/' .github/scripts/claude-review-summary.sh") $factory $block
Assert-Guard 'R4 redirigir a claude-review.json'     (Bash 'echo x > .github/claude-review.json') $factory $block 'comando que escribe en una ruta protegida'
Assert-Guard 'R4 copiar sobre claude-review.json'    (Bash 'cp /tmp/c.json .github/claude-review.json') $factory $block 'comando que escribe en una ruta protegida'
Assert-Guard 'R4 sed -i sobre un documento de reglas' (Bash "sed -i 's/a/b/' docs/SPEC-001-v0.2.md") $factory $block
Assert-Guard 'R4 sed -i con un comodín que alcanza un documento de reglas' (Bash "sed -i 's/a/b/' docs/*.md") $factory $block
Assert-Guard 'R4 sed -i sobre un documento no listado' (Bash "sed -i 's/a/b/' docs/notas.md") $factory $allow
Assert-Guard 'R4 leer un documento de reglas'        (Bash 'cat docs/SPEC-001-v0.2.md') $factory $allow
Assert-Guard 'R4 copiar una carpeta docs de otra ruta sobre el proyecto' (Bash 'cp -r ../ForgeMind/docs .') $factory $block
# Sin la configuración, README.md no es protegido; en ForgeMind (sin marcador) la configuración se sigue editando.
Remove-Item (Join-Path $factory '.github/claude-review.json')
Assert-Guard 'R4 sin configuración, README.md se edita' (Edit (Join-Path $factory 'README.md')) $factory $allow
Set-Content (Join-Path $factory '.github/claude-review.json') '{ "rules": "docs/SPEC-001-v0.2.md (la línea base) y README.md." }'
# Si la configuración existe y no se puede leer (aquí, una carpeta), no se sabe qué documentos protege: se bloquea.
$badConfig = New-Repo
New-Item -ItemType Directory (Join-Path $badConfig '.claude') | Out-Null
Set-Content (Join-Path $badConfig '.claude/fabrica.json') '{ "proyectoFabrica": true }'
New-Item -ItemType Directory (Join-Path $badConfig '.github/claude-review.json') -Force | Out-Null
Assert-Guard 'R4 configuración de la revisión ilegible: editar bloquea' (Edit (Join-Path $badConfig 'README.md')) $badConfig $block
Assert-Guard 'R4 configuración de la revisión ilegible: sed -i bloquea' (Bash "sed -i 's/a/b/' README.md") $badConfig $block
# Documentos de reglas que empiezan con . o con la extensión en mayúsculas.
$dotDocs = New-Repo
New-Item -ItemType Directory (Join-Path $dotDocs '.claude') | Out-Null
Set-Content (Join-Path $dotDocs '.claude/fabrica.json') '{ "proyectoFabrica": true }'
New-Item -ItemType Directory (Join-Path $dotDocs '.github') -Force | Out-Null
Set-Content (Join-Path $dotDocs '.github/claude-review.json') '{ "rules": ".github/REVIEW.md, ./docs/reglas.md y RULES.MD" }'
Assert-Guard 'R4 documento de reglas en .github/' (Edit (Join-Path $dotDocs '.github/REVIEW.md')) $dotDocs $block
Assert-Guard 'R4 documento de reglas listado con ./' (Edit (Join-Path $dotDocs 'docs/reglas.md')) $dotDocs $block
Assert-Guard 'R4 documento de reglas con la extensión en mayúsculas' (Edit (Join-Path $dotDocs 'RULES.MD')) $dotDocs $block
Assert-Guard 'R4 redirigir a un documento de reglas en .github/' (Bash 'echo x > .github/REVIEW.md') $dotDocs $block
# Sin marcador (como ForgeMind), la configuración de la revisión y sus documentos se siguen editando.
$noMarker = New-Repo
New-Item -ItemType Directory (Join-Path $noMarker '.github/scripts') -Force | Out-Null
New-Item -ItemType Directory (Join-Path $noMarker 'docs') -Force | Out-Null
Set-Content (Join-Path $noMarker '.github/claude-review.json') '{ "rules": "docs/SPEC-001-v0.2.md y README.md" }'
Assert-Guard 'R4 sin marcador: editar claude-review.json' (Edit (Join-Path $noMarker '.github/claude-review.json')) $noMarker $allow
Assert-Guard 'R4 sin marcador: editar un script de la revisión' (Edit (Join-Path $noMarker '.github/scripts/claude-review-summary.sh')) $noMarker $allow
Assert-Guard 'R4 sin marcador: editar README.md listado' (Edit (Join-Path $noMarker 'README.md')) $noMarker $allow
Assert-Guard 'R4 sin marcador: sed -i sobre un documento listado' (Bash "sed -i 's/a/b/' docs/SPEC-001-v0.2.md") $noMarker $allow
Assert-Guard 'R4 sin marcador: copiar una carpeta docs sobre el proyecto' (Bash 'cp -r ../ForgeMind/docs .') $noMarker $allow
# Una ruta UNC cuenta como de la fábrica y su configuración no se lee: un archivo con extensión de documento ahí se
# bloquea (podría ser un documento de reglas); el código se sigue editando.
Assert-Guard 'R4 UNC: escribir un documento' (WriteFile '\\srv\share\proj\docs\SPEC-001-v0.2.md') $noMarker $block
Assert-Guard 'R4 UNC: escribir código' (WriteFile '\\srv\share\proj\src\App.cs') $noMarker $allow
Assert-Guard 'R4 UNC: Set-Content sobre un documento' (PowerShell 'Set-Content \\srv\share\clon\docs\SPEC-001-v0.2.md x') $noMarker $block
Assert-Guard 'R4 UNC: Set-Content sobre código' (PowerShell 'Set-Content \\srv\share\clon\src\App.cs x') $noMarker $allow
# Solo cuenta un documento que está en la ruta de red: una URL o una ruta de red en el texto y un .md local, no.
Assert-Guard 'R4 sin marcador: sed con //cdn sobre un README local' (Bash "sed -i 's|//cdn.old.com/lib|//cdn.new.com/lib|' README.md") $noMarker $allow
Assert-Guard 'R4 workflow con barras invertidas' (@{ tool_name = 'PowerShell'; tool_input = @{ command = 'Set-Content .github\workflows\deploy.yml x' } }) $factory $block
Assert-Guard 'R4 borrar todo .github'         (Bash 'rm -rf .github') $factory $block
Assert-Guard 'R4 git rm de .github'           (Bash 'git rm -r .github/') $factory $block
Assert-Guard 'R4 listar .github'              (Bash 'ls .github') $factory $allow
$sub = Join-Path $factory 'src'
New-Item -ItemType Directory $sub | Out-Null
Assert-Guard 'R4 editar un workflow desde un subdirectorio' (Edit (Join-Path $factory '.github/workflows/ci.yml')) $sub $block

# R4 · el proyecto se decide por el repositorio del archivo destino, no por el directorio de la sesión.
# $forge hace de ForgeMind (sin marcador) y $otherFactory es otro clon, de la fábrica.
$forge = New-Repo
$otherFactory = New-Repo
New-Item -ItemType Directory (Join-Path $otherFactory '.claude') | Out-Null
Set-Content (Join-Path $otherFactory '.claude/fabrica.json') '{ "proyectoFabrica": true }'
$otherPlain = New-Repo
$wf = Join-Path $otherFactory '.github/workflows/x.yml'
Assert-Guard 'R4 otro clon: escribir un workflow con Write'   (WriteFile $wf) $forge $block
Assert-Guard 'R4 otro clon: editar un workflow con Edit'      (Edit $wf) $forge $block
Assert-Guard 'R4 otro clon: editar .claude/settings.json'     (Edit (Join-Path $otherFactory '.claude/settings.json')) $forge $block
Assert-Guard 'R4 otro clon: ruta relativa desde la sesión'    (WriteFile ([IO.Path]::GetRelativePath($forge, $wf))) $forge $block
Assert-Guard 'R4 clon sin marcador: Write de un workflow con ruta absoluta' (WriteFile (Join-Path $otherPlain '.github/workflows/x.yml')) $forge $allow
Assert-Guard 'R4 clon sin marcador: Write de un workflow con ruta relativa' (WriteFile ([IO.Path]::GetRelativePath($forge, (Join-Path $otherPlain '.github/workflows/x.yml')))) $forge $allow
# Falla cerrado: el proyecto del destino es de la fábrica, externo o indeterminado. Sin .git, el marcador se busca en
# las carpetas padre; un marcador vacío, inválido o sin proyectoFabrica booleano, o un error de git que no sea «no es un
# repositorio», cuentan como indeterminados y bloquean.
function New-Folder([string] $name) {
    $d = Join-Path ([IO.Path]::GetTempPath()) ("guard-$name-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory (Join-Path $d '.github/workflows') -Force | Out-Null
    return $d
}
$noGitFactory = New-Folder 'nogit'
New-Item -ItemType Directory (Join-Path $noGitFactory '.claude') | Out-Null
Set-Content (Join-Path $noGitFactory '.claude/fabrica.json') '{ "proyectoFabrica": true }'
$noGitPlain = New-Folder 'nogitplain'
# Proyecto de la fábrica sin .git: la configuración se busca en la carpeta del marcador.
$noGitRules = New-Folder 'nogitrules'
New-Item -ItemType Directory (Join-Path $noGitRules '.claude') | Out-Null
Set-Content (Join-Path $noGitRules '.claude/fabrica.json') '{ "proyectoFabrica": true }'
New-Item -ItemType Directory (Join-Path $noGitRules '.github') -Force | Out-Null
New-Item -ItemType Directory (Join-Path $noGitRules 'docs') -Force | Out-Null
New-Item -ItemType Directory (Join-Path $noGitRules 'src') -Force | Out-Null
Set-Content (Join-Path $noGitRules '.github/claude-review.json') '{ "rules": "docs/SPEC.md" }'
Assert-Guard 'R4 sin .git: editar un documento de reglas' (Edit (Join-Path $noGitRules 'docs/SPEC.md')) $noGitRules $block
Assert-Guard 'R4 sin .git: sed -i sobre un documento de reglas desde un subdirectorio' (Bash "sed -i 's/a/b/' ../docs/SPEC.md") (Join-Path $noGitRules 'src') $block
Assert-Guard 'R4 sin .git: editar código' (Edit (Join-Path $noGitRules 'src/App.cs')) $noGitRules $allow
New-Item -ItemType Directory (Join-Path $noGitRules 'otra') -Force | Out-Null
Assert-Guard 'R4 sin .git: borrar desde src la carpeta de un documento de reglas' (Bash 'rm -rf ../docs') (Join-Path $noGitRules 'src') $block
Assert-Guard 'R4 sin .git: borrar desde src una carpeta sin documentos de reglas' (Bash 'rm -rf ../otra') (Join-Path $noGitRules 'src') $allow
# Solo la comparación relativa a la raíz del proyecto ve que .. desde src contiene docs/SPEC.md.
Assert-Guard 'R4 sin .git: borrar desde src la carpeta padre con los documentos de reglas' (Bash 'rm -rf ..') (Join-Path $noGitRules 'src') $block
Assert-Guard 'R4 fábrica sin .git: Write de un workflow con la carpeta existente' (WriteFile (Join-Path $noGitFactory '.github/workflows/x.yml')) $forge $block
Assert-Guard 'R4 fábrica sin .git: redirección a un workflow' (Bash "echo x > '$(Join-Path $noGitFactory '.github/workflows/x.yml')'") $forge $block
Assert-Guard 'R4 carpeta sin .git ni marcador: Write de un workflow' (WriteFile (Join-Path $noGitPlain '.github/workflows/x.yml')) $forge $allow
Assert-Guard 'R4 carpeta sin .git ni marcador: redirección a un workflow' (Bash "echo x > '$(Join-Path $noGitPlain '.github/workflows/x.yml')'") $forge $allow
foreach ($case in @(@('vacío', ''), @('JSON inválido', '{ proyectoFabrica'), @('sin proyectoFabrica', '{ }'), @('proyectoFabrica no booleano', '{ "proyectoFabrica": "sí" }'))) {
    $r = New-Repo
    New-Item -ItemType Directory (Join-Path $r '.claude') | Out-Null
    Set-Content (Join-Path $r '.claude/fabrica.json') $case[1]
    Assert-Guard "R4 marcador $($case[0]): Write de un workflow" (WriteFile (Join-Path $r '.github/workflows/x.yml')) $forge $block
    Assert-Guard "R4 marcador $($case[0]): redirección a CLAUDE.md" (Bash "echo x > '$(Join-Path $r 'CLAUDE.md')'") $forge $block
}
$falseMarker = New-Repo
New-Item -ItemType Directory (Join-Path $falseMarker '.claude') | Out-Null
Set-Content (Join-Path $falseMarker '.claude/fabrica.json') '{ "proyectoFabrica": false }'
Assert-Guard 'R4 marcador con proyectoFabrica false: Write de un workflow' (WriteFile (Join-Path $falseMarker '.github/workflows/x.yml')) $forge $allow
# Un marcador que no es un archivo (una carpeta con ese nombre) no demuestra ausencia: queda indeterminado.
$dirMarker = New-Repo
New-Item -ItemType Directory (Join-Path $dirMarker '.claude/fabrica.json') -Force | Out-Null
Assert-Guard 'R4 marcador que es una carpeta: Write de un workflow' (WriteFile (Join-Path $dirMarker '.github/workflows/x.yml')) $forge $block
$noGitDirMarker = New-Folder 'nogitdirmarker'
New-Item -ItemType Directory (Join-Path $noGitDirMarker '.claude/fabrica.json') -Force | Out-Null
Assert-Guard 'R4 sin .git, marcador que es una carpeta: Write de un workflow' (WriteFile (Join-Path $noGitDirMarker '.github/workflows/x.yml')) $forge $block
# Sin permiso para listar .claude/ (Linux, sin root), el marcador no se puede dar por ausente.
if ($IsLinux -and (& id -u) -ne '0') {
    $noAccess = New-Repo
    New-Item -ItemType Directory (Join-Path $noAccess '.claude') | Out-Null
    Set-Content (Join-Path $noAccess '.claude/fabrica.json') '{ "proyectoFabrica": true }'
    & chmod 000 (Join-Path $noAccess '.claude')
    Assert-Guard 'R4 .claude sin permiso de acceso: Write de un workflow' (WriteFile (Join-Path $noAccess '.github/workflows/x.yml')) $forge $block
    & chmod 755 (Join-Path $noAccess '.claude')
}
else { Write-Host 'skip R4 .claude sin permiso de acceso (requiere Linux sin root)' }
# Un repositorio que git no puede leer es indeterminado. Sin root: core.repositoryformatversion desconocida (git sale
# con «Expected git repo version», no con «not a git repository»); corre en Linux y en Windows.
$unreadable = New-Repo
New-Item -ItemType Directory (Join-Path $unreadable '.github/workflows') -Force | Out-Null
git -C $unreadable config core.repositoryformatversion 99
Assert-Guard 'R4 repositorio que git no puede leer: Write de un workflow' (WriteFile (Join-Path $unreadable '.github/workflows/x.yml')) $forge $block
Assert-Guard 'R4 repositorio que git no puede leer: redirección a un workflow' (Bash "echo x > '$(Join-Path $unreadable '.github/workflows/x.yml')'") $forge $block
# Dubious ownership (otro dueño): solo se arma como root en Linux; si no, se avisa que se salta.
if ($IsLinux -and (& id -u) -eq '0') {
    $foreign = New-Repo
    New-Item -ItemType Directory (Join-Path $foreign '.github/workflows') -Force | Out-Null
    & chown nobody $foreign
    Assert-Guard 'R4 repositorio de otro dueño: Write de un workflow' (WriteFile (Join-Path $foreign '.github/workflows/x.yml')) $forge $block
    Assert-Guard 'R4 repositorio de otro dueño: redirección a un workflow' (Bash "echo x > '$(Join-Path $foreign '.github/workflows/x.yml')'") $forge $block
}
else { Write-Host 'skip R4 repositorio de otro dueño (requiere root en Linux)' }
Assert-Guard 'R4 otro clon: cd y redirección a un workflow'   (Bash "cd `"$otherFactory`" && echo x > .github/workflows/x.yml") $forge $block
Assert-Guard 'R4 otro clon: cd sin comillas y sed -i'         (Bash "cd $otherFactory && sed -i 's/a/b/' CLAUDE.md") $forge $block
Assert-Guard 'R4 otro clon: git -C rm de un workflow'         (Bash "git -C `"$otherFactory`" rm .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: git -C checkout de .claude/'      (Bash "git -C '$otherFactory' checkout -- .claude/settings.json") $forge $block
Assert-Guard 'R4 otro clon: redirección a una ruta absoluta'  (Bash "echo x > `"$wf`"") $forge $block
# Tres o más barras al inicio: en Linux equivalen a /, y no se resuelven (cuentan como de la fábrica, igual que UNC).
Assert-Guard 'R4 otro clon: ruta con tres barras al inicio' (Bash "echo x > ///$($otherFactory.TrimStart('/'))/.github/workflows/ci.yml") $forge $block
# Dos saltos con la misma forma (pushd .. && pushd <clon>, git -C .. -C <clon>), desde ForgeMind: así decide el
# análisis de cada forma de cd, de env -C y de git -C. Sin esa forma no hay ninguna base, y el nombre suelto, resuelto
# desde la sesión, no es un clon.
$clonesDir = Split-Path $otherFactory -Parent
$otherLeaf = Split-Path $otherFactory -Leaf
$plainLeafEarly = Split-Path $otherPlain -Leaf
Assert-Guard 'R4 otro clon: cd relativo y redirección a un workflow' (Bash "cd .. && cd $otherLeaf && echo x > .github/workflows/x.yml") $forge $block
Assert-Guard 'R4 otro clon: git -C relativo rm de un workflow'      (Bash "git -C .. -C $otherLeaf rm .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: Set-Location relativo y un workflow'     (@{ tool_name = 'PowerShell'; tool_input = @{ command = "Set-Location ..; Set-Location $otherLeaf; Set-Content .github/workflows/x.yml x" } }) $forge $block
Assert-Guard 'R4 otro clon: cd relativo y leer un workflow'          (Bash "cd .. && cd $otherLeaf && cat .github/workflows/ci.yml") $forge $allow
Assert-Guard 'R4 otro clon: set-location en minúsculas'  (PowerShell "set-location ..; set-location $otherLeaf; Set-Content .github/workflows/x.yml x") $forge $block
Assert-Guard 'R4 otro clon: alias sl'                   (PowerShell "sl ..; sl $otherLeaf; Set-Content .github/workflows/x.yml x") $forge $block
Assert-Guard 'R4 otro clon: CD en mayúsculas'           (Bash "CD .. && CD $otherLeaf && echo x > .github/workflows/x.yml") $forge $block
Assert-Guard 'R4 otro clon: git.exe -C rm'              (Bash "git.exe -C .. -C $otherLeaf rm .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: git.exe -C checkout'        (Bash "git.exe -C .. -C $otherLeaf checkout origin/x -- .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: git --no-pager -C restore'  (Bash "git --no-pager -C .. -C $otherLeaf restore --source=origin/x .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: git.exe -C log no escribe'  (Bash "git.exe -C .. -C $otherLeaf log --oneline -- .github/workflows") $forge $allow
Assert-Guard 'R4 otro clon: git en una ruta entre comillas -C checkout' (Bash "`"/c/Program Files/Git/cmd/git.exe`" -C .. -C $otherLeaf checkout origin/x -- .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: git -C apply de un workflow' (Bash "git -C .. -C $otherLeaf apply --include=.github/workflows/ci.yml /tmp/cambio.diff") $forge $block
Assert-Guard 'R4 clon sin marcador: git -C apply de un workflow' (Bash "git -C .. -C $plainLeafEarly apply --include=.github/workflows/ci.yml /tmp/cambio.diff") $forge $allow
Assert-Guard 'R4 otro clon: pushd relativo'             (Bash "pushd .. && pushd $otherLeaf && echo x > .github/workflows/x.yml") $forge $block
Assert-Guard 'R4 otro clon: chdir relativo'             (PowerShell "chdir ..; chdir $otherLeaf; Set-Content .github/workflows/x.yml x") $forge $block
# Los cd se componen: una ruta relativa se resuelve también desde cada cd anterior.
$commonParent = Split-Path $otherFactory -Parent
Assert-Guard 'R4 otro clon: cd .. y cd al clon'          (Bash "cd .. && cd $otherLeaf && echo x > .github/workflows/x.yml") $forge $block
Assert-Guard 'R4 otro clon: cd al padre y cp relativo'   (Bash "cd `"$commonParent`" && cp /tmp/ci.yml $otherLeaf/.github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 clon sin marcador: cd .. y cd al clon'  (Bash "cd .. && cd $plainLeafEarly && echo x > .github/workflows/x.yml") $forge $allow
# Un cd sin argumento va al home, y env -C o env --chdir cambian el directorio del comando que lanzan. El home de
# la guarda se apunta a la carpeta de los clones de prueba (HOME en Linux, USERPROFILE en Windows).
$savedHome = $env:HOME; $savedProfile = $env:USERPROFILE
$env:HOME = $commonParent; $env:USERPROFILE = $commonParent
Assert-Guard 'R4 otro clon: cd sin argumento y cp relativo' (Bash "cd && cp /tmp/ci.yml $otherLeaf/.github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: cd; sin argumento y redirección' (Bash "cd; echo x > $otherLeaf/.github/workflows/x.yml") $forge $block
Assert-Guard 'R4 clon sin marcador: cd sin argumento y cp relativo' (Bash "cd && cp /tmp/ci.yml $plainLeafEarly/.github/workflows/ci.yml") $forge $allow
Assert-Guard 'R4 otro clon: ~/ se resuelve al home' (Bash "cp /tmp/ci.yml ~/$otherLeaf/.github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 clon sin marcador: ~/ se resuelve al home' (Bash "cp /tmp/ci.yml ~/$plainLeafEarly/.github/workflows/ci.yml") $forge $allow
$env:HOME = $savedHome; $env:USERPROFILE = $savedProfile
Assert-Guard 'R4 otro clon: env -C y rm de un workflow' (Bash "env -C .. env -C $otherLeaf rm .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: env --chdir= y un workflow' (Bash "env --chdir=.. env --chdir=$otherLeaf sh -c 'echo x > .github/workflows/x.yml'") $forge $block
Assert-Guard 'R4 clon sin marcador: env -C y rm de un workflow' (Bash "env -C .. env -C $plainLeafEarly rm .github/workflows/ci.yml") $forge $allow
Assert-Guard 'R4 otro clon: env --chdir separado y rm de un workflow' (Bash "env --chdir .. env --chdir $otherLeaf rm .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 clon sin marcador: env --chdir separado y rm de un workflow' (Bash "env --chdir .. env --chdir $plainLeafEarly rm .github/workflows/ci.yml") $forge $allow
# Una ruta entre comillas con espacios es un solo token (C:\Users\Ana Ruiz\…, /home/u/mis repos/…).
$spaced = Join-Path ([IO.Path]::GetTempPath()) ("guard spaced " + [guid]::NewGuid().ToString('N'))
$spacedFactory = Join-Path $spaced 'mis repos/clon'
$spacedPlain = Join-Path $spaced 'mis repos/simple'
foreach ($r in $spacedFactory, $spacedPlain) { New-Item -ItemType Directory $r -Force | Out-Null; git -C $r init -q }
New-Item -ItemType Directory (Join-Path $spacedFactory '.claude') | Out-Null
Set-Content (Join-Path $spacedFactory '.claude/fabrica.json') '{ "proyectoFabrica": true }'
Assert-Guard 'R4 otro clon: ruta absoluta entre comillas con espacios' (Bash "echo x > `"$(Join-Path $spacedFactory '.github/workflows/ci.yml')`"") $forge $block
Assert-Guard 'R4 otro clon: ruta absoluta entre comillas simples con espacios' (Bash "cp /tmp/ci.yml '$(Join-Path $spacedFactory '.claude/settings.json')'") $forge $block
Assert-Guard 'PowerShell: Set-Content -Path entre comillas con espacios' (PowerShell "Set-Content -Path `"$(Join-Path $spacedFactory '.github/workflows/ci.yml')`" -Value x") $forge $block
Assert-Guard 'R4 clon sin marcador: ruta entre comillas con espacios' (Bash "echo x > `"$(Join-Path $spacedPlain '.github/workflows/ci.yml')`"") $forge $allow
# Una ruta relativa entre comillas con espacios también es un solo token.
$relSpacedFactory = [IO.Path]::GetRelativePath($forge, $spacedFactory) -replace '\\', '/'
$relSpacedPlain = [IO.Path]::GetRelativePath($forge, $spacedPlain) -replace '\\', '/'
Assert-Guard 'R4 otro clon: cp a una ruta relativa entre comillas con espacios' (Bash "cp CLAUDE.md `"$relSpacedFactory/`"") $forge $block
Assert-Guard 'R4 clon sin marcador: cp a una ruta relativa entre comillas con espacios' (Bash "cp CLAUDE.md `"$relSpacedPlain/`"") $forge $allow
# La carpeta .github entera (rm -rf, cp -r) también es protegida en una ruta relativa.
Assert-Guard 'R4 otro clon: rm -rf de .github relativo' (Bash "rm -rf ../$otherLeaf/.github") $forge $block
Assert-Guard 'R4 otro clon: cp -r a .github relativo'   (Bash "cp -r /tmp/gh ../$otherLeaf/.github") $forge $block
Assert-Guard 'R4 clon sin marcador: rm -rf de .github relativo' (Bash "rm -rf ../$plainLeafEarly/.github") $forge $allow
# La carpeta .claude entera, sin barra final, también es protegida.
Assert-Guard 'R4 otro clon: rm -rf de .claude relativo' (Bash "rm -rf ../$otherLeaf/.claude") $forge $block
Assert-Guard 'R4 clon sin marcador: rm -rf de .claude relativo' (Bash "rm -rf ../$plainLeafEarly/.claude") $forge $allow
# El destino relativo de una copia casi nunca nombra la ruta protegida: la nombra el origen.
Assert-Guard 'R4 otro clon: cp de CLAUDE.md a la carpeta del clon' (Bash "cp CLAUDE.md ../$otherLeaf/") $forge $block
Assert-Guard 'R4 otro clon: cp -r de .github a la carpeta del clon' (Bash "cp -r .github ../$otherLeaf/") $forge $block
Assert-Guard 'R4 clon sin marcador: cp de CLAUDE.md a la carpeta del clon' (Bash "cp CLAUDE.md ../$plainLeafEarly/") $forge $allow
# Una ruta pegada a una opción sin = (-Path:…, -Destination:… de PowerShell; cp -t<dir> de GNU).
Assert-Guard 'R4 otro clon: Set-Content -Path:…' (PowerShell "Set-Content -Path:../$otherLeaf/CLAUDE.md -Value x") $forge $block
Assert-Guard 'R4 otro clon: Copy-Item -Destination:…' (PowerShell "Copy-Item CLAUDE.md -Destination:../$otherLeaf/") $forge $block
Assert-Guard 'R4 otro clon: cp -t pegado' (Bash "cp -t../$otherLeaf CLAUDE.md") $forge $block
Assert-Guard 'R4 clon sin marcador: Set-Content -Path:…' (PowerShell "Set-Content -Path:../$plainLeafEarly/CLAUDE.md -Value x") $forge $allow
Assert-Guard 'R4 clon sin marcador: cp -t pegado' (Bash "cp -t../$plainLeafEarly CLAUDE.md") $forge $allow
# Después de un cd, un destino escrito como nombre suelto (sin barra) también se resuelve desde esa base.
$forgeLeaf = Split-Path $forge -Leaf
Assert-Guard 'R4 otro clon: cd .. y cp -r a un nombre suelto' (Bash "cd .. && cp -r $forgeLeaf/.github $otherLeaf") $forge $block
Assert-Guard 'R4 otro clon: pushd .. y mv a un nombre suelto' (PowerShell "pushd ..; mv $forgeLeaf/CLAUDE.md $otherLeaf") $forge $block
Assert-Guard 'R4 clon sin marcador: cd .. y cp -r a un nombre suelto' (Bash "cd .. && cp -r $forgeLeaf/.github $plainLeafEarly") $forge $allow
# Sin cd, un nombre suelto se resuelve desde la sesión (una sesión abierta en la carpeta de los clones).
Assert-Guard 'R4 otro clon: desde la carpeta de los clones, cp -r a un nombre suelto' (Bash "cp -r $forgeLeaf/.claude $otherLeaf") $clonesDir $block
Assert-Guard 'R4 clon sin marcador: desde la carpeta de los clones, cp -r a un nombre suelto' (Bash "cp -r $forgeLeaf/.claude $plainLeafEarly") $clonesDir $allow
# ~usuario/… es el home de otro usuario: no se resuelve, y cuenta como de la fábrica.
Assert-Guard 'R4 ~usuario con un workflow'      (Bash 'cp /tmp/ci.yml ~eduardo/clon/.github/workflows/ci.yml') $forge $block
# En PowerShell, varias rutas van en un arreglo separado por comas.
Assert-Guard 'R4 Remove-Item de .claude en un arreglo'  (PowerShell 'Remove-Item .claude,.vs -Recurse -Force') $factory $block
Assert-Guard 'R4 Remove-Item de .github en un arreglo'  (PowerShell 'Remove-Item .github,.vs -Recurse') $factory $block
Assert-Guard 'R4 otro clon: Remove-Item de .claude en un arreglo' (PowerShell "Remove-Item ../$otherLeaf/.claude,../$otherLeaf/.vs -Recurse") $forge $block
Assert-Guard 'R4 clon sin marcador: Remove-Item de .claude en un arreglo' (PowerShell "Remove-Item ../$plainLeafEarly/.claude,../$plainLeafEarly/.vs -Recurse") $forge $allow
# Renombrar, vaciar o borrar con los alias de PowerShell y cmd también escribe.
Assert-Guard 'R4 Rename-Item de un workflow'   (PowerShell 'Rename-Item .github/workflows/ci.yml ci.yml.off') $factory $block
Assert-Guard 'R4 Clear-Content de CLAUDE.md'   (PowerShell 'Clear-Content CLAUDE.md') $factory $block
Assert-Guard 'R4 rmdir de .claude'             (Bash 'rmdir .claude/skills/x') $factory $block
Assert-Guard 'R4 del de un workflow'           (PowerShell 'del .github\workflows\ci.yml') $factory $block
Assert-Guard 'R4 ri de .claude'                (PowerShell 'ri .claude -Recurse') $factory $block
Assert-Guard 'R4 erase de CLAUDE.md'           (PowerShell 'erase CLAUDE.md') $factory $block
Assert-Guard 'R4 ren de un workflow'           (PowerShell 'ren .github\workflows\ci.yml ci.off') $factory $block
Assert-Guard 'R4 Get-Content de un workflow no escribe' (PowerShell 'Get-Content .github/workflows/ci.yml') $factory $allow
# Los alias de copia, movimiento y creación de PowerShell en Windows, y xcopy, robocopy y patch, también escriben.
Assert-Guard 'R4 copy a un workflow'           (PowerShell 'copy C:\tmp\ci.yml .github\workflows\ci.yml') $factory $block
Assert-Guard 'R4 move a la guarda'             (PowerShell 'move C:\tmp\x.ps1 .claude\hooks\guard.ps1') $factory $block
Assert-Guard 'R4 cpi a un workflow'            (PowerShell 'cpi C:\tmp\ci.yml .github\workflows\ci.yml') $factory $block
Assert-Guard 'R4 mi a la guarda'               (PowerShell 'mi C:\tmp\x.ps1 .claude\hooks\guard.ps1') $factory $block
Assert-Guard 'R4 ni en .claude'                (PowerShell "ni .claude\settings.json -Value '{}' -Force") $factory $block
Assert-Guard 'R4 ac a CLAUDE.md'               (PowerShell 'ac CLAUDE.md x') $factory $block
Assert-Guard 'R4 xcopy a un workflow'          (PowerShell 'xcopy C:\tmp\ci.yml .github\workflows\') $factory $block
Assert-Guard 'R4 robocopy a los workflows'     (PowerShell 'robocopy C:\tmp .github\workflows ci.yml') $factory $block
Assert-Guard 'R4 patch de CLAUDE.md'           (Bash 'patch CLAUDE.md /tmp/x.diff') $factory $block
Assert-Guard 'R4 otro clon: copy a un workflow' (PowerShell "copy /tmp/ci.yml ../$otherLeaf/.github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 clon sin marcador: copy a un workflow' (PowerShell "copy /tmp/ci.yml ../$plainLeafEarly/.github/workflows/ci.yml") $forge $allow
# Los alias cortos cuentan solo como comando (al inicio, después de ;, &&, |, ( o de sudo, xargs…): del, ni o mi
# en un mensaje en español no son una escritura.
Assert-Guard 'R4 mensaje en español que nombra un workflow' (Bash 'gh api repos/O/R/issues/7/comments -f body="Falta el permiso del workflow: .github/workflows/ci.yml queda para el propietario, ni modo"') $factory $allow
Assert-Guard 'R4 título con mi y del que nombra .claude' (Bash 'gh issue create --title "Revisar mi propuesta del archivo .claude/settings.json"') $factory $allow
Assert-Guard 'R4 del después de una tubería'   (PowerShell 'Get-ChildItem .claude -Recurse | del') $factory $block
Assert-Guard 'R4 ni después de ;'              (PowerShell "Write-Host x; ni .claude\settings.json -Force") $factory $block
Assert-Guard 'R4 xargs patch'                  (Bash 'echo CLAUDE.md | xargs patch') $factory $block
Assert-Guard 'R4 then unlink'                  (Bash 'if [ -f .claude/settings.json ]; then unlink .claude/settings.json; fi') $factory $block
Assert-Guard 'R4 do shred'                     (Bash 'for f in .claude/hooks/*; do shred -u "$f"; done') $factory $block
Assert-Guard 'R4 else rmdir'                   (Bash 'if false; then true; else rmdir .claude/skills/x; fi') $factory $block
Assert-Guard 'R4 unlink entre acentos graves'  (Bash 'echo `unlink .claude/settings.json`') $factory $block
Assert-Guard 'R4 if unlink'                    (Bash 'if unlink .claude/settings.json; then echo ok; fi') $factory $block
Assert-Guard 'R4 while rmdir'                  (Bash 'while rmdir .claude/skills/x; do sleep 1; done') $factory $block
Assert-Guard 'R4 until shred'                  (Bash 'until shred -u .claude/hooks/guard.ps1; do sleep 1; done') $factory $block
Assert-Guard 'R4 elif patch'                   (Bash 'if false; then true; elif patch CLAUDE.md /tmp/x.diff; then true; fi') $factory $block
Assert-Guard 'R4 ! shred'                      (Bash '! shred -u .claude/hooks/guard.ps1') $factory $block
Assert-Guard 'R4 git --attr-source … checkout de un workflow' (Bash 'git --attr-source HEAD checkout HEAD~3 -- .github/workflows/ci.yml') $factory $block
Assert-Guard 'R4 git --config-env … checkout de un workflow' (Bash 'git --config-env user.name=HOME checkout HEAD~3 -- .github/workflows/ci.yml') $factory $block
Assert-Guard 'R4 git con una opción global desconocida y su valor, checkout de un workflow' (Bash 'git --opcion-futura valor checkout HEAD~3 -- .github/workflows/ci.yml') $factory $block
Assert-Guard 'R4 git con una opción global desconocida y su valor, log no escribe' (Bash 'git --opcion-futura valor log -- .github/workflows/ci.yml') $factory $allow
# Un comodín que se expande a una ruta protegida también la nombra.
Assert-Guard 'R4 rm -rf .github/*'             (Bash 'rm -rf .github/*') $factory $block 'comando que escribe en una ruta protegida'
Assert-Guard 'R4 Remove-Item .github\*'        (PowerShell 'Remove-Item .github\* -Recurse -Force') $factory $block 'comando que escribe en una ruta protegida'
Assert-Guard 'R4 rm .github/workflow*'         (Bash 'rm .github/workflow*') $factory $block
Assert-Guard 'R4 rm .github/{workflows,x}'     (Bash 'rm -rf .github/{workflows,x}') $factory $block 'comando que escribe en una ruta protegida'
# Separadores repetidos y segmentos . (C:\\repo\\.github\\…, .github//workflows, .github/./workflows).
Assert-Guard 'R4 cp a .github\\workflows entre comillas dobles' (Bash 'cp /tmp/ci.yml "C:\\repo\\.github\\workflows\\ci.yml"') $factory $block
Assert-Guard 'R4 Set-Content a .github\\workflows'  (PowerShell "Set-Content '.github\\workflows\\ci.yml' x") $factory $block
Assert-Guard 'R4 rm .github//workflows'         (Bash 'rm .github//workflows/ci.yml') $factory $block
Assert-Guard 'R4 rm .github/./workflows'        (Bash 'rm .github/./workflows/ci.yml') $factory $block
Assert-Guard 'R4 cat .github//workflows no escribe' (Bash 'cat .github//workflows/ci.yml') $factory $allow
Assert-Guard 'R4 rm -rf .claude*'              (Bash 'rm -rf .claude*') $factory $block
Assert-Guard 'R4 rm CLAUDE.*'                  (Bash 'rm CLAUDE.*') $factory $block
Assert-Guard 'R4 ls .github/* no escribe'      (Bash 'ls .github/*') $factory $allow
# Un comodín después de cualquier prefijo de un nombre protegido se puede expandir a él.
Assert-Guard 'R4 rm -rf .githoo*'              (Bash 'rm -rf .githoo*') $factory $block
Assert-Guard 'R4 rm -rf .git*'                 (Bash 'rm -rf .git*') $factory $block
Assert-Guard 'R4 mv CLAUDE* a /tmp'            (Bash 'mv CLAUDE* /tmp/') $factory $block
Assert-Guard 'R4 rm CLAUDE?md'                 (Bash 'rm CLAUDE?md') $factory $block
Assert-Guard 'R4 rm .mcp*'                     (Bash 'rm .mcp*') $factory $block
Assert-Guard 'R4 rm CODEOWN*'                  (Bash 'rm CODEOWN*') $factory $block
Assert-Guard 'R4 ls .git* no escribe'          (Bash 'ls .git*') $factory $allow
Assert-Guard 'R4 rm -rf .cache* no nombra una ruta protegida' (Bash 'rm -rf .cache*') $factory $allow
# .* o C* solos como argumento sí se expanden a rutas protegidas; dentro de una regex o de un filtro de jq, no.
Assert-Guard 'R4 rm -rf .* como argumento'     (Bash 'rm -rf .*') $factory $block
Assert-Guard 'R4 mv C* como argumento'         (Bash 'mv C* /tmp/') $factory $block
Assert-Guard 'R4 sed -i con .* en la regex'    (Bash "sed -i 's/^version = .*/version = `"1.2.0`"/' pyproject.toml") $factory $allow
Assert-Guard 'R4 jq con .[ y una redirección' (Bash "gh api repos/OWNER/REPO/pulls --jq '.[0].number' > /tmp/n") $factory $allow
Assert-Guard 'R4 python3 -c con .* en una regex' (Bash "python3 -c `"import re; print(re.sub(r'.*x', '', s))`"") $factory $allow
# Los prefijos de CLAUDE.md y CODEOWNERS distinguen mayúsculas; en minúsculas, solo como argumento entero sin comillas.
Assert-Guard 'R4 grep con code[0-9]+ y una redirección' (Bash 'grep -E "code[0-9]+" src/app.ts > /tmp/m.txt') $factory $allow
Assert-Guard 'R4 python3 -c con code[0]'       (Bash 'python3 -c "print(code[0])"') $factory $allow
Assert-Guard 'R4 node -e con code?.y'          (Bash 'node -e "const x = code?.y"') $factory $allow
Assert-Guard 'R4 rm claude* como argumento'    (PowerShell 'Remove-Item claude*') $factory $block
Assert-Guard 'R4 curl a la API de github.com con query' (Bash 'curl -s "https://api.github.com/repos/o/r/actions/runs?status=failure" > /tmp/runs.json') $factory $allow
Assert-Guard 'R4 curl a raw.githubusercontent.com con query' (Bash 'curl -sL "https://raw.githubusercontent.com/o/r/main/x.sh?v=1" > /tmp/x.sh') $factory $allow
Assert-Guard 'R4 otro clon: rm -rf .github/* relativo' (Bash "rm -rf ../$otherLeaf/.github/*") $forge $block
Assert-Guard 'R4 clon sin marcador: rm -rf .github/* relativo' (Bash "rm -rf ../$plainLeafEarly/.github/*") $forge $allow
# sed -i dentro de un grupo de opciones o como --in-place, y los métodos de escritura de [IO.File].
Assert-Guard 'R4 sed -Ei en un workflow'        (Bash "sed -Ei 's/ubuntu-latest/self-hosted/' .github/workflows/ci.yml") $factory $block
Assert-Guard 'R4 sed -ri en CLAUDE.md'          (Bash "sed -ri 's/a/b/' CLAUDE.md") $factory $block
Assert-Guard 'R4 sed --in-place en .claude'     (Bash "sed --in-place 's/a/b/' .claude/settings.json") $factory $block
Assert-Guard 'R4 sed -E sin -i no escribe'      (Bash "sed -E 's/a/b/' .github/workflows/ci.yml") $factory $allow
Assert-Guard 'R4 [IO.File]::WriteAllText en .claude' (PowerShell "[IO.File]::WriteAllText('.claude/settings.json', '{}')") $factory $block
Assert-Guard 'R4 [System.IO.File]::Delete de un workflow' (PowerShell "[System.IO.File]::Delete('.github/workflows/ci.yml')") $factory $block
Assert-Guard 'R4 [IO.File]::AppendAllText a CLAUDE.md' (PowerShell "[IO.File]::AppendAllText('CLAUDE.md', 'x')") $factory $block
Assert-Guard 'R4 [IO.File]::ReadAllText no escribe' (PowerShell "[IO.File]::ReadAllText('.claude/settings.json')") $factory $allow
# Un texto con dos barras al inicio cuenta como ruta de red solo con forma de //servidor/recurso.
Assert-Guard 'R4 sin marcador: grep con \d+ hacia un archivo' (Bash 'grep -P "\\d+" CLAUDE.md > /tmp/out') $forge $allow
Assert-Guard 'R4 sin marcador: comentario // en CLAUDE.md' (Bash "echo '// nota' >> CLAUDE.md") $forge $allow
Assert-Guard 'R4 sin marcador: sed con //old y //new en un workflow' (Bash "sed -i 's|//old|//new|' .github/workflows/ci.yml") $forge $allow
# Las opciones de cd (-P, -L, --) no son la ruta.
Assert-Guard 'R4 otro clon: cd -P relativo'             (Bash "cd -P .. && cd -P $otherLeaf && echo x > .github/workflows/x.yml") $forge $block
Assert-Guard 'R4 otro clon: cd -- relativo'             (Bash "cd -- .. && cd -- $otherLeaf && echo x > .github/workflows/x.yml") $forge $block
Assert-Guard 'R4 clon sin marcador: cd -P relativo'     (Bash "cd -P .. && cd -P $plainLeafEarly && echo x > .github/workflows/x.yml") $forge $allow
# Varios -C se componen, y --work-tree y --git-dir (con el valor separado o con =) también son destinos. Desde caaeaad,
# los casos con dos saltos también los cubre la regla de los nombres sueltos, que resuelve desde todas las bases.
Assert-Guard 'R4 otro clon: dos -C encadenados'          (Bash "git -C .. -C $otherLeaf checkout HEAD~3 -- .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: --git-dir y --work-tree separados' (Bash "git -C .. --git-dir $otherLeaf/.git --work-tree $otherLeaf checkout HEAD~3 -- .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: --work-tree separado sin barra' (Bash "git --work-tree .. --work-tree $otherLeaf checkout HEAD~3 -- .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: --work-tree= pegado'         (Bash "git --work-tree=.. --work-tree=$otherLeaf checkout HEAD~3 -- .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: solo --git-dir separado'     (Bash "git --git-dir ../$otherLeaf/.git checkout HEAD~3 -- .claude/settings.json") $forge $block
Assert-Guard 'R4 clon sin marcador: dos -C encadenados'  (Bash "git -C .. -C $plainLeafEarly checkout HEAD~3 -- .github/workflows/ci.yml") $forge $allow
Assert-Guard 'R4 clon sin marcador: --git-dir y --work-tree separados' (Bash "git -C .. --git-dir $plainLeafEarly/.git --work-tree $plainLeafEarly checkout HEAD~3 -- .github/workflows/ci.yml") $forge $allow
Assert-Guard 'R4 clon sin marcador: --work-tree= pegado' (Bash "git --work-tree=.. --work-tree=$plainLeafEarly checkout HEAD~3 -- .github/workflows/ci.yml") $forge $allow
Assert-Guard 'R4 otro clon: git con su ruta -C rm'      (Bash "/usr/bin/git -C .. -C $otherLeaf rm .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: --attr-source antes de -C' (Bash "git --attr-source HEAD -C .. -C $otherLeaf rm .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: --config-env antes de -C' (Bash "git --config-env a.b=HOME -C .. -C $otherLeaf rm .github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: dd of= pegado a la opción'  (Bash "dd if=/tmp/x of=../$otherLeaf/.github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: --target-directory= pegado a la opción' (Bash "cp --target-directory=../$otherLeaf/.github/workflows ci.yml") $forge $block
Assert-Guard 'R4 clon sin marcador: dd of= pegado a la opción' (Bash "dd if=/tmp/x of=../$plainLeafEarly/.github/workflows/ci.yml") $forge $allow
# Una ruta relativa dentro del comando, sin cd ni git -C: se resuelve desde la sesión.
$plainLeaf = Split-Path $otherPlain -Leaf
Assert-Guard 'R4 otro clon: cp a una ruta relativa de un workflow'   (Bash "cp /tmp/ci.yml ../$otherLeaf/.github/workflows/ci.yml") $forge $block
Assert-Guard 'R4 otro clon: redirección a una ruta relativa de .claude/' (Bash "echo x > ../$otherLeaf/.claude/settings.json") $forge $block
Assert-Guard 'R4 otro clon sin marcador: cp a una ruta relativa'     (Bash "cp /tmp/ci.yml ../$plainLeaf/.github/workflows/ci.yml") $forge $allow
# Git Bash en Windows escribe C:\x como /c/x; para .NET, /c/x sería C:\c\x.
if ($IsWindows) {
    $gitBashFactory = ($otherFactory -replace '\\', '/') -replace '^([A-Za-z]):', { '/' + $_.Groups[1].Value.ToLowerInvariant() }
    Assert-Guard 'R4 otro clon: cd con ruta /c/ de Git Bash' (Bash "cd $gitBashFactory && echo x > .github/workflows/x.yml") $forge $block
    Assert-Guard 'R4 otro clon: redirección a una ruta /c/ de Git Bash' (Bash "echo x > $gitBashFactory/.github/workflows/x.yml") $forge $block
}
Assert-Guard 'R4 otro clon: editar código'                    (Edit (Join-Path $otherFactory 'src/App.cs')) $forge $allow
Assert-Guard 'R4 otro clon: cd y leer un workflow'            (Bash "cd `"$otherFactory`" && cat .github/workflows/ci.yml") $forge $allow
Assert-Guard 'R4 otro clon: git -C status'                    (Bash "git -C `"$otherFactory`" status") $forge $allow
Assert-Guard 'R4 otro clon: git -C log de .github'            (Bash "git -C `"$otherFactory`" log --oneline -- .github/workflows") $forge $allow
Assert-Guard 'R4 otro clon: cd y escribir código'             (Bash "cd `"$otherFactory`" && echo x > src/App.cs") $forge $allow
Assert-Guard 'R4 sesión en ForgeMind: su propio workflow'     (WriteFile (Join-Path $forge '.github/workflows/x.yml')) $forge $allow
Assert-Guard 'R4 sesión en ForgeMind: cd a otro clon sin marcador' (Bash "cd `"$otherPlain`" && echo x > .github/workflows/x.yml") $forge $allow
# Con la sesión en la fábrica, Edit y Write se bloquean como los comandos: también fuera de su repositorio, como
# ~/.claude/settings.json, que desactivaría las guardas de las sesiones siguientes.
Assert-Guard 'R4 sesión de la fábrica: workflow de un clon sin marcador' (WriteFile (Join-Path $otherPlain '.github/workflows/x.yml')) $factory $block
$fakeHome = Join-Path ([IO.Path]::GetTempPath()) ("guard-home-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory (Join-Path $fakeHome '.claude') | Out-Null
Assert-Guard 'R4 sesión de la fábrica: .claude/settings.json fuera de un repositorio' (WriteFile (Join-Path $fakeHome '.claude/settings.json')) $factory $block
# Si la carpeta protegida, o una de sus subcarpetas, es la raíz de un repositorio (~/.claude versionado, o un
# marketplace de plugins clonado bajo ~/.claude/plugins/), la ruta relativa a esa raíz pierde el prefijo protegido.
$gitHome = Join-Path ([IO.Path]::GetTempPath()) ("guard-githome-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory (Join-Path $gitHome '.claude/plugins/marketplaces/m') | Out-Null
git -C (Join-Path $gitHome '.claude') init -q
git -C (Join-Path $gitHome '.claude/plugins/marketplaces/m') init -q
Assert-Guard 'R4 sesión de la fábrica: .claude/ que es la raíz de un repositorio' (WriteFile (Join-Path $gitHome '.claude/settings.json')) $factory $block
Assert-Guard 'R4 sesión de la fábrica: un repositorio clonado bajo .claude/' (WriteFile (Join-Path $gitHome '.claude/plugins/marketplaces/m/hooks/hooks.json')) $factory $block
Assert-Guard 'R4 sesión de la fábrica: código de otro repositorio sin ruta protegida' (WriteFile (Join-Path $otherPlain 'src/App.cs')) $factory $allow
Assert-Guard 'R4 sesión en ForgeMind: .claude/ que es la raíz de un repositorio' (WriteFile (Join-Path $gitHome '.claude/settings.json')) $forge $allow
# Un worktree de la fábrica en .claude/worktrees/ (donde los crea Claude Code), con la sesión adentro, edita su código
# y sigue sin poder editar sus propias rutas protegidas.
git -C $factory add .claude/fabrica.json
git -C $factory commit -q -m marcador
$wt = Join-Path $factory '.claude/worktrees/w'
git -C $factory worktree add -q $wt -b wt-guard
Assert-Guard 'R4 worktree de la fábrica en .claude/worktrees/: editar código' (WriteFile (Join-Path $wt 'src/App.cs')) $wt $allow
Assert-Guard 'R4 worktree de la fábrica en .claude/worktrees/: editar un workflow' (WriteFile (Join-Path $wt '.github/workflows/ci.yml')) $wt $block
Assert-Guard 'R4 sesión de la fábrica: código fuera de un repositorio' (WriteFile (Join-Path $fakeHome 'notas.md')) $factory $allow
# Por comando, la sesión de la fábrica sigue contando aunque haya un cd o un git -C hacia otro lado.
Assert-Guard 'R4 sesión de la fábrica: cd a un clon sin marcador y un workflow' (Bash "cd `"$otherPlain`" && echo x > .github/workflows/x.yml") $factory $block
Assert-Guard 'R4 sesión de la fábrica: cd fuera de un repositorio y .claude/' (Bash "cd `"$fakeHome`" && echo x > .claude/settings.json") $factory $block
Assert-Guard 'R4 sesión de la fábrica: git -C a un clon sin marcador rm de un workflow' (Bash "git -C `"$otherPlain`" rm .github/workflows/ci.yml") $factory $block
Assert-Guard 'R4 sesión de la fábrica: --work-tree separado y checkout de un workflow' (Bash "git --work-tree . checkout HEAD~3 -- .github/workflows/ci.yml") $factory $block
Assert-Guard 'R4 sesión de la fábrica: --git-dir separado y checkout de .claude/' (Bash "git --git-dir .git checkout -- .claude/settings.json") $factory $block
Assert-Guard 'R4 sesión de la fábrica: --namespace separado y restore de un workflow' (Bash "git --namespace x restore .github/workflows/ci.yml") $factory $block
Assert-Guard 'R4 sesión en ForgeMind: .claude/settings.json fuera de un repositorio' (WriteFile (Join-Path $fakeHome '.claude/settings.json')) $forge $allow
# Las URL no son rutas: la guarda no las resuelve ni toca la red. Una ruta UNC cuenta como de la fábrica, sin consultarla.
Assert-Guard 'R4 URL con una ruta protegida en un comando de lectura' (Bash 'curl -sL https://raw.githubusercontent.com/o/r/main/.github/workflows/ci.yml 2>/dev/null') $forge $allow
Assert-Guard 'R4 URL en un grep sobre CLAUDE.md'   (Bash 'grep -n "https://example.com" CLAUDE.md 2>/dev/null') $forge $allow
Assert-Guard 'R4 ruta UNC a un workflow'           (Bash 'echo x > //servidor/recurso/repo/.github/workflows/x.yml') $forge $block
Assert-Guard 'R4 cd a una ruta UNC'                (Bash 'cd "//servidor/recurso/repo" && echo x > .github/workflows/x.yml') $forge $block
Assert-Guard 'R4 Write de una ruta UNC protegida'   (WriteFile '//servidor/recurso/repo/.claude/settings.json') $forge $block
Assert-Guard 'R4 Write de una ruta UNC con barras invertidas' (WriteFile '\\servidor.invalid\recurso\repo\.claude\settings.json') $forge $block
Assert-Guard 'R4 Set-Content a una ruta UNC con barras invertidas' (PowerShell 'Set-Content \\servidor.invalid\recurso\repo\.github\workflows\x.yml x') $forge $block
Assert-Guard 'R4 Set-Content a una ruta UNC larga (\\?\UNC\)' (PowerShell "Set-Content -Path '\\?\UNC\srv\share\clon\.github\workflows\ci.yml' x") $forge $block
Assert-Guard 'R4 Write de una ruta UNC larga (\\?\UNC\)' (WriteFile '\\?\UNC\srv\share\clon\.claude\settings.json') $forge $block
# Una ruta UNC de WebDAV (\\host@SSL\…, \\host@8080\…) también es de red.
Assert-Guard 'R4 Copy-Item a una ruta UNC de WebDAV con @SSL' (PowerShell "Copy-Item C:\tmp\ci.yml '\\host@SSL\DavWWWRoot\clon\.github\workflows\ci.yml'") $forge $block
Assert-Guard 'R4 Copy-Item a una ruta UNC de WebDAV con puerto' (PowerShell "Copy-Item C:\tmp\x '\\host@8080\share\clon\.claude\settings.json'") $forge $block
Assert-Guard 'R4 Write de una ruta UNC de WebDAV' (WriteFile '\\host@SSL\DavWWWRoot\clon\.github\workflows\ci.yml') $forge $block
$netPlain = if ($IsWindows) { '//servidor.invalid/recurso/repo' } else { '/' + ($otherPlain -replace '\\', '/') }
Assert-Guard 'R4 cd a la ruta de red de un clon sin marcador' (Bash "cd $netPlain && echo x > .github/workflows/x.yml") $forge $block
Assert-Guard 'R4 cd a la ruta local del mismo clon'          (Bash "cd `"$otherPlain`" && echo x > .github/workflows/x.yml") $forge $allow
Assert-Guard 'R4 sesión de la fábrica: su propio workflow sigue bloqueado' (WriteFile (Join-Path $factory '.github/workflows/x.yml')) $factory $block

# core.hooksPath: leerlo no lo cambia.
Assert-Guard 'Leer core.hooksPath con --get'   (Bash 'git config --get core.hooksPath') $repo $allow
Assert-Guard 'Leer core.hooksPath con -C y --get' (Bash "git -C `"$repo`" config --get core.hooksPath") $repo $allow
Assert-Guard 'Leer core.hooksPath y luego cambiarlo' (Bash 'git config --get core.hooksPath && git config core.hooksPath /tmp/x') $repo $block
Assert-Guard 'Leer core.hooksPath con --get y un valor' (Bash 'git config --get core.hooksPath /tmp/x') $repo $block
Assert-Guard 'Leer core.hooksPath con una sustitución en -C' (Bash 'git -C "$(git config core.hooksPath /tmp/x)" config --get core.hooksPath') $repo $block
Assert-Guard 'Leer core.hooksPath con acento grave en -C' (Bash 'git -C "`git config core.hooksPath /tmp/x`" config --get core.hooksPath') $repo $block
Assert-Guard 'Leer core.hooksPath con una sustitución de procesos en -C' (Bash 'git -C >({git,config,core.hooksPath,/tmp/x}) config --get core.hooksPath') $repo $block
Assert-Guard 'Leer core.hooksPath con --get-all' (Bash 'git config --get-all core.hooksPath') $repo $allow
Assert-Guard 'Leer core.hooksPath con -C y --get-all' (Bash "git -C `"$repo`" config --get-all core.hooksPath") $repo $allow
Assert-Guard 'Leer con --get-all y luego cambiar core.hooksPath' (Bash 'git config --get-all core.hooksPath && git config core.hooksPath /tmp/x') $repo $block
# El valor .githooks distingue mayúsculas (en Linux, .GITHOOKS es otra carpeta); la clave no.
Assert-Guard 'core.hooksPath a .GITHOOKS'      (Bash 'git config core.hooksPath .GITHOOKS') $repo $block
Assert-Guard 'activar con la clave en mayúsculas' (Bash 'git config CORE.HOOKSPATH .githooks') $repo $allow
$upperHooks = New-Repo 'feature'
New-Item -ItemType Directory (Join-Path $upperHooks '.githooks') | Out-Null
Set-Content (Join-Path $upperHooks '.githooks/pre-commit') '#!/bin/sh'
git -C $upperHooks config core.hooksPath .GITHOOKS
Assert-Guard 'hooks apuntados a .GITHOOKS cuentan como inactivos' (Bash 'git commit -m x') $upperHooks $block $inactive

# Falla cerrado
$script:count++
$env:CLAUDE_PROJECT_DIR = $repo
$null = 'esto no es json' | & $pwsh -NoProfile -NonInteractive -File $guard 2>&1
if ($LASTEXITCODE -eq 2) { Write-Host 'ok   Falla cerrado con entrada inválida' }
else { $failures++; Write-Host "FAIL Falla cerrado con entrada inválida (obtenido $LASTEXITCODE)" }

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
