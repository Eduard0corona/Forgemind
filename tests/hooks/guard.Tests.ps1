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
# Issue #25, hallazgo 1: un cd en la condición de if, while, until o elif, o el cd.. y cd\ de PowerShell, también
# cambia el repositorio. La sesión está en $repo (hooks activos) y el cd va hacia $hooked (inactivos): sin la regla,
# RH revisa solo $repo y el push sale de $hooked sin pre-push.
Assert-Guard 'cd en la condición de if'        (Bash "if cd '$hooked'; then git push origin HEAD; fi") $repo $block $unresolved
Assert-Guard 'cd en la condición de while'     (Bash "while cd '$hooked'; do git push origin HEAD; break; done") $repo $block $unresolved
Assert-Guard 'cd en la condición de until'     (Bash "until cd '$hooked'; do sleep 1; done; git push origin HEAD") $repo $block $unresolved
Assert-Guard 'cd en la condición de elif'      (Bash "if false; then true; elif cd '$hooked'; then git push origin HEAD; fi") $repo $block $unresolved
Assert-Guard 'PowerShell: cd.. a mitad del comando' (PowerShell 'git status; cd..; git push origin HEAD') $repo $block $unresolved
Assert-Guard 'PowerShell: cd\ a mitad del comando'  (PowerShell 'git status; cd\; git push origin HEAD') $repo $block $unresolved
Assert-Guard 'condición de if sin cd no bloquea' (Bash "if git diff --quiet; then git commit -m x; fi") $repo $allow
Assert-Guard 'while sin cd no bloquea'         (Bash "while false; do git push origin HEAD; done") $repo $allow
Assert-Guard 'una palabra que empieza con cd no es cd' (Bash "if cdk synth; then git commit -m x; fi") $repo $allow
# El brazo de un case: el cd va justo después de ).
Assert-Guard 'cd en el brazo de un case'       (Bash "case x in x) cd '$hooked' && git commit -m m;; esac") $repo $block $unresolved
Assert-Guard 'case sin cd no bloquea'          (Bash "case x in x) git commit -m m;; esac") $repo $allow
# Un cd en cualquier posición después del inicio se bloquea, sin depender de la palabra que lo antecede: command,
# builtin, time o una asignación también cambian el directorio de la shell.
Assert-Guard 'cd después de command'           (Bash "command cd '$hooked' && git commit -m m") $repo $block $unresolved
Assert-Guard 'cd después de builtin'           (Bash "builtin cd '$hooked' && git commit -m m") $repo $block $unresolved
Assert-Guard 'cd después de time'              (Bash "time cd '$hooked' && git push origin HEAD") $repo $block $unresolved
Assert-Guard 'cd después de una asignación'    (Bash "FOO=1 cd '$hooked' && git commit -m m") $repo $block $unresolved
Assert-Guard 'PowerShell: Set-Location después de una asignación' (PowerShell "`$x = Set-Location '$hooked'; git push origin HEAD") $repo $block $unresolved
# En PowerShell, una asignación sin espacios también ejecuta el cd; en bash, FOO=cd solo asigna el texto.
Assert-Guard 'PowerShell: cd pegado a una asignación' (PowerShell "`$null=cd '$hooked'; git commit -m m") $repo $block $unresolved
Assert-Guard 'PowerShell: Set-Location pegado a una asignación' (PowerShell "`$null=Set-Location '$hooked'; git push origin HEAD") $repo $block $unresolved
Assert-Guard 'bash: asignar el texto cd no cambia de directorio' (Bash "X=cd && git commit -m m") $repo $allow
# En PowerShell, el nombre del comando puede ir pegado a un paréntesis: Set-Location('<ruta>').
Assert-Guard 'PowerShell: Set-Location con paréntesis' (PowerShell "git status; Set-Location('$hooked'); git commit -m m") $repo $block $unresolved
Assert-Guard 'PowerShell: cd con paréntesis'   (PowerShell "git status; cd(`"$hooked`"); git push origin HEAD") $repo $block $unresolved
# El mensaje de -am (y de otras opciones cortas combinadas con m) también se tapa: mencionar cd ahí no es un cd.
Assert-Guard 'cd en el mensaje de commit -am'   (Bash 'git commit -am "fix(guarda): RH ve un cd en el brazo de un case"') $repo $allow
Assert-Guard 'cd en el mensaje de commit -sam'  (Bash "git commit -sam 'usa cd al inicio'") $repo $allow
# La máscara de las opciones combinadas no tapa la cadena que bash ejecuta (bash -cm, bash -em).
Assert-Guard 'bash -cm no es un mensaje'       (Bash "bash -cm `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'bash -em no es un mensaje'       (Bash "bash -em `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'bash -cm con git -C sí se revisa' (Bash "bash -cm `"git -C '$hooked' commit -m x`"") $repo $block $inactive
Assert-Guard 'bash -cm con git -C hacia hooks activos' (Bash "bash -cm `"git -C '$repo' commit -m x`"") $hooked $allow
Assert-Guard 'bash -c -am no es un mensaje'    (Bash "bash -c -am `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'bash -c -vm con git -C sí se revisa' (Bash "bash -c -vm `"git -C '$hooked' commit -m x`"") $repo $block $inactive
# La opción combinada se tapa solo como mensaje de git commit, tag, merge o stash; en otro comando se revisa.
Assert-Guard 'bash -vm no es un mensaje de git' (Bash "bash -vm `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'otro comando con -am y $(git -C …)' (Bash "foo -am `"`$(git -C '$hooked' commit -m x)`"") $repo $block $inactive
Assert-Guard 'otro comando con -am y $(git -C …), hooks activos' (Bash "foo -am `"`$(git -C '$repo' commit -m x)`"") $hooked $allow
# Una sustitución después de un git commit no hereda su contexto: su opción combinada no es el mensaje de ese commit.
Assert-Guard '$(bash -c -am …) después de un git commit' (Bash "git commit -m wip `$(bash -c -am `"cd '$hooked' && git push origin HEAD`")") $repo $block $unresolved
Assert-Guard 'bash -c -am después de git commit y &&' (Bash "git commit -m wip && bash -c -am `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'bash -c -am después de git commit y ;' (Bash "git commit -m wip; bash -c -am `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'bash -c -am en acentos graves después de git commit' (Bash "git commit -m wip ``bash -c -am `"cd '$hooked' && git push origin HEAD`"``") $repo $block $unresolved
# Un mensaje entre comillas dobles con $(…) o acento grave se ejecuta: no se tapa, tampoco en -am.
Assert-Guard 'git commit -am con $(cd … && git push)' (Bash "git commit -am `"`$(cd '$hooked' && git push origin HEAD)`"") $repo $block $unresolved
Assert-Guard 'git commit -m con $(git -C … commit)'   (Bash "git commit -m `"`$(git -C '$hooked' commit -am y)`"") $repo $block $inactive
Assert-Guard 'git commit -am con comillas simples y $(…) es texto' (Bash "git commit -am 'usa `$(cd x) en el mensaje'") $repo $allow
Assert-Guard 'git commit -m con acento grave'    (Bash "git commit -m `"``cd '$hooked' && git push origin HEAD```"") $repo $block $unresolved
Assert-Guard 'PowerShell: git commit -m con $(…)' (PowerShell "git commit -m `"`$(cd '$hooked'; git push origin HEAD)`"") $repo $block $unresolved
Assert-Guard 'PowerShell: mensaje con acento grave de escape es texto' (PowerShell 'git commit -m "usa `"x`" y luego cd aquí"') $repo $allow
# Un separador dentro de un mensaje anterior (fix(x): …, a; b) no corta el segmento de la opción siguiente.
Assert-Guard 'gh pr create con título con paréntesis y cd en el cuerpo' (Bash "gh pr create --title `"fix(guarda): RH ve un cd`" --body `"usa cd al inicio`" && git push origin HEAD") $repo $allow
Assert-Guard 'git commit con dos -m y paréntesis en el primero' (Bash 'git commit -m "fix(x): a" -m "usa cd al inicio"') $repo $allow
Assert-Guard 'git commit con dos -m y ; en el primero' (Bash 'git commit -m "a; b" -m "usa cd al inicio"') $repo $allow
# git o gh tienen que ser el comando del segmento (después de las asignaciones), no una palabra suelta en él.
Assert-Guard 'A=git B=commit bash -c -am no es un mensaje' (Bash "A=git B=commit bash -c -am `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'A=git bash -c -m no es un mensaje' (Bash "A=git bash -c -m `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'asignación antes de git commit -m con cd en el mensaje' (Bash 'LANG=C git commit -m "usa cd al inicio"') $repo $allow
Assert-Guard 'else git commit -m con cd en el mensaje' (Bash 'if git diff --cached --quiet; then true; else git commit -m "usa cd al inicio"; fi') $repo $allow
Assert-Guard 'sudo git commit -m con cd en el mensaje' (Bash 'sudo git commit -m "usa cd al inicio"') $repo $allow
Assert-Guard 'PowerShell: git entre comillas con cd en el mensaje' (PowerShell '& "C:\Program Files\Git\cmd\git.exe" commit -m "usa cd al inicio"') $repo $allow
Assert-Guard 'PowerShell: $x = git commit -m con cd en el mensaje' (PowerShell '$x = git commit -m "usa cd al inicio"') $repo $allow
Assert-Guard 'un programa entre comillas que no es git no tapa -m' (Bash "`"bash`" -c -m `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'sudo bash -c -m no es un mensaje' (Bash "sudo bash -c -m `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
# Al cerrar una sustitución o una condición, el comando que sigue ya no es el git de adentro.
Assert-Guard '$(git status) y luego bash -c -m' (Bash "`$(git status >/dev/null) bash -c -m `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard '$(git commit --dry-run) y luego bash -c -am' (Bash "`$(git commit --dry-run >/dev/null) bash -c -am `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'PowerShell: if (git status) { bash -c -m }' (PowerShell "if (git status) { bash -c -m `"cd '$hooked' && git push origin HEAD`" }") $repo $block $unresolved
Assert-Guard 'case con git commit -m y cd en el mensaje' (Bash 'case x in x) git commit -m "usa cd al inicio";; esac') $repo $allow
Assert-Guard 'PowerShell: if { git commit -m } con cd en el mensaje' (PowerShell 'if ($true) { git commit -m "usa cd al inicio" }') $repo $allow
# El nombre calificado por módulo (Microsoft.PowerShell.Management\Set-Location) salta un alias: también es un cd.
Assert-Guard 'PowerShell: Set-Location calificado por módulo al inicio' (PowerShell "Microsoft.PowerShell.Management\Set-Location '$hooked'; git commit -m m") $repo $block $unresolved
Assert-Guard 'PowerShell: Push-Location calificado por módulo a mitad' (PowerShell "Write-Host x; Microsoft.PowerShell.Management\Push-Location '$hooked'; git push origin HEAD") $repo $block $unresolved
Assert-Guard 'PowerShell: una ruta con \cd\ no es un cd' (PowerShell "Get-Content C:\cd\notas.txt; git commit -m m") $repo $allow
# En PowerShell, las comillas tipográficas también cierran una cadena: un mensaje que las lleva no se tapa.
$ldq = [string][char]0x201C; $rsq = [string][char]0x2019
Assert-Guard 'PowerShell: comilla tipográfica dentro de -m' (PowerShell ("git commit -m `"nota " + $ldq + "; Set-Location '$hooked'; git push origin HEAD; " + $ldq + " fin`"")) $repo $block $unresolved
Assert-Guard 'PowerShell: comilla tipográfica simple dentro de -m' (PowerShell ("git commit -m 'nota " + $rsq + "; Set-Location ''$hooked''; git push origin HEAD; " + $rsq + " fin'")) $repo $block $unresolved
Assert-Guard 'Bash: una comilla tipográfica es texto en -m' (Bash ("git commit -m `"usa " + $ldq + "x" + $ldq + " y luego cd al inicio`"")) $repo $allow
# Con una comilla tipográfica antes del mensaje, en PowerShell no se sabe qué cadenas ASCII se emparejan: no se tapa.
Assert-Guard 'PowerShell: comilla tipográfica antes de un mensaje con cd' (PowerShell ("Write-Host " + $ldq + "hola" + $ldq + "; git commit -m `"usa cd al inicio`"")) $repo $block $unresolved
Assert-Guard 'PowerShell: mensaje ASCII con cd sin comillas tipográficas' (PowerShell 'Write-Host "hola"; git commit -m "usa cd al inicio"') $repo $allow
$lsq = [string][char]0x2018; $rsq2 = [string][char]0x2019
Assert-Guard 'PowerShell: comilla tipográfica que abre una cadena antes de -m' (PowerShell ("git commit " + $lsq + " -m ' ; Set-Location '$hooked' ; git push origin HEAD ; '" + $rsq2)) $repo $block $unresolved
# En bash, $'…' admite \' adentro: con uno antes del mensaje no se sabe qué cadenas se emparejan.
Assert-Guard "bash: `$'…' antes de -m desarma las cadenas" (Bash "git commit `$'\'' ' -m ' && cd '$hooked' && git push origin HEAD; echo ' '") $repo $block $unresolved
Assert-Guard "bash: mensaje entre comillas simples con cd, sin `$'…' antes" (Bash "git commit -m 'usa cd al inicio'") $repo $allow
# En bash, una comilla escapada fuera de comillas (\' o \") es un carácter, no abre una cadena: con una antes o dentro
# del mensaje no se sabe qué cadenas se emparejan, y no se tapa.
Assert-Guard "bash: \' fuera de comillas antes de -m" (Bash "git commit -m x\' -m 'usa -m ' && git -C '$hooked' push origin HEAD && echo 'ok'") $repo $block $inactive
Assert-Guard "bash: `$'x\'' en -m" (Bash "git commit -m `$'x\' -m ' && git -C '$hooked' push origin HEAD && echo 'ok'") $repo $block $inactive
Assert-Guard 'bash: \" fuera de comillas antes de -m' (Bash "git commit -m x\`" -m `"usa -m `" && git -C '$hooked' push origin HEAD && echo `"ok`"") $repo $block $inactive
Assert-Guard 'bash: mensaje sin comillas escapadas se sigue tapando' (Bash "git commit -m 'usa cd al inicio' && git -C '$repo' push origin HEAD") $repo $allow
# Una comilla en el cuerpo de un heredoc sin comillas en la etiqueta, o en un comentario #, no abre una cadena en bash:
# con uno antes del mensaje, no se tapa.
Assert-Guard 'bash: heredoc sin comillas con apóstrofo antes de -m' (Bash "cat > /tmp/n.txt <<EOF`nit's`nEOF`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'bash: comentario con apóstrofo antes de -m' (Bash "git status # it's`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'bash: heredoc con la etiqueta entre comillas antes de -m se sigue tapando' (Bash "cat > /tmp/n.txt <<'EOF'`nit's`nEOF`ngit commit -m 'usa cd al inicio'") $repo $allow
# Un heredoc con la etiqueta entre comillas cuyo cuerpo sigue en el comando (otro consumidor que cat > archivo) también.
Assert-Guard 'bash: heredoc entre comillas leído por una tubería antes de -m' (Bash "cat <<'EOF' | wc -l`nit's`nEOF`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'bash: heredoc entre comillas de grep antes de -m' (Bash "grep -c x <<'A'`nit's`nA`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
# En PowerShell, una comilla en un comentario (# o <# #>) o en un here-string antes del mensaje tampoco abre una cadena.
Assert-Guard 'PowerShell: comentario # con apóstrofo antes de -m' (PowerShell "git status # it's`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'PowerShell: comentario de bloque con apóstrofo antes de -m' (PowerShell "<# it's #>`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'PowerShell: here-string literal con apóstrofo antes de -m' (PowerShell "`$x = @'`nit's`n'@`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'PowerShell: here-string doble con comilla doble antes de -m' (PowerShell "`$x = @`"`ndi `"hola it's`n`"@`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'PowerShell: subexpresión con comillas anidadas antes de -m' (PowerShell "`$v = `"`$(echo `"it's`")`"; echo '; git commit -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
# Frontera en bash: antes del mensaje, un carácter fuera de la lista blanca (acento grave, $(, ${, #…), \', \", <<\, una
# \ antes de un metacarácter o seguida de espacio, o un heredoc vivo deja el mensaje sin tapar; la \ de una ruta, no.
Assert-Guard 'bash: comentario después de ) antes de -m' (Bash "(true)# it's`necho '; git commit -m ' && git -C '$hooked' push origin HEAD && echo 'z'") $repo $block $inactive
Assert-Guard 'bash: heredoc con la etiqueta citada con \ antes de -m' (Bash "cat <<\EOF`nit's`nEOF`necho '; git commit -m ' && git -C '$hooked' push origin HEAD && echo 'z'") $repo $block $inactive
Assert-Guard 'bash: sustitución con comillas anidadas antes de -m' (Bash "v=`"`$(echo `"it's`")`"; echo '; git commit -m ' && git -C '$hooked' push origin HEAD && echo 'z'") $repo $block $inactive
Assert-Guard 'bash: git add y git log alrededor de un commit con cd en el mensaje se siguen tapando' (Bash "git add -A && git commit -m 'usa cd al inicio' && git log -1") $repo $allow
Assert-Guard 'bash: dos commits con mensajes entre comillas simples, cd en el segundo, se siguen tapando' (Bash "git commit -m 'a' && git commit -m 'usa cd al inicio'") $repo $allow
# Una barra invertida de una ruta de Windows antes del mensaje no cambia cómo se emparejan las comillas: se sigue tapando.
Assert-Guard 'bash: ruta de Windows con \ antes del mensaje con cd se sigue tapando' (Bash "echo C:\Users\x\repo; git commit -m 'usa cd al inicio'") $repo $allow
Assert-Guard 'bash: expansión ${} con comillas anidadas antes de -m' (Bash "v=`"`${v:-`"it's`"}`"; echo '; git commit -m ' && git -C '$hooked' push origin HEAD && echo 'z'") $repo $block $inactive
# Heredoc antes del mensaje: solo cuenta como quitado el de etiqueta entre comillas que termina la palabra (la forma de
# Remove-HeredocBodies). <<'EOF'X cierra en EOFX, <<'EO'F en EOF y <<'E F' no es esa forma: su cuerpo sigue.
Assert-Guard 'bash: heredoc <<''EOF''X antes de -m' (Bash "cat > /tmp/n.txt <<'EOF'X`nit's`nEOFX`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'bash: heredoc <<''EO''F antes de -m' (Bash "cat > /tmp/n.txt <<'EO'F`nit's`nEOF`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'bash: heredoc <<''E F'' antes de -m' (Bash "cat > /tmp/n.txt <<'E F'`nit's`nE F`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
# Gramática positiva del comando: -m y similares solo se tapan como opción de git commit, tag, merge, stash o notes, o
# de gh pr, issue o release. git submodule foreach y git bisect run ejecutan lo que sigue.
Assert-Guard 'bash: git submodule foreach bash -c -m' (Bash "git submodule foreach bash -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: git bisect run bash -c -m' (Bash "git bisect run bash -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: git tag -a -m con cd en el mensaje se sigue tapando' (Bash "git tag -a v1 -m 'usa cd al inicio' && git push origin v1") $repo $allow
Assert-Guard 'bash: git -C repo commit -m con cd en el mensaje se sigue tapando' (Bash "git -C '$repo' commit -m 'usa cd al inicio'") $repo $allow
# El ( corta el segmento aunque no haya $( antes: una sustitución de proceso o un paréntesis no heredan el git anterior.
Assert-Guard 'bash: sustitución de proceso después de git commit' (Bash "git commit -m wip <(bash -c -am `"git -C '$hooked' push origin HEAD`")") $repo $block $inactive
Assert-Guard 'PowerShell: paréntesis después de git commit' (PowerShell "git commit -m wip (bash -c -am `"git -C '$hooked' push origin HEAD`")") $repo $block $inactive
Assert-Guard 'bash: heredoc de cat a archivo con el cierre con espacio final antes de -m' (Bash "cat > /tmp/n.txt <<'EOF'`nit's`nEOF `ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
# Con CRLF, bash toma el \r como parte de la etiqueta y del cierre: el cuerpo puede seguir en el comando. No se tapa.
Assert-Guard 'bash: heredoc de cat a archivo con CRLF antes de -m' (Bash "cat > /tmp/n.txt <<'E'`r`ngit commit -m '`r`nE`r`ngit -C '$hooked' push origin HEAD # '`r`n") $repo $block $inactive
# En PowerShell, un \r suelto también termina la sentencia: corta el segmento.
Assert-Guard 'PowerShell: \r suelto antes de bash -c -m' (PowerShell "git commit -a`rbash -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'PowerShell: CRLF y mensaje con cd se sigue tapando' (PowerShell "git status`r`ngit commit -m 'usa cd al inicio'") $repo $allow
Assert-Guard 'PowerShell: here-string con \r suelto antes de -m' (PowerShell "`$x = @'`rit's`r'@`recho '; git commit -m '; git -C '$hooked' push origin HEAD; 'Q'") $repo $block $inactive
# El ) corta el segmento: en if (git commit --dry-run) then bash -c -m "…", el comando del -m es bash, no git.
Assert-Guard 'bash: ) corta el segmento después de git commit' (Bash "if (git commit --dry-run) then bash -c -m `"git -C '$hooked' push origin HEAD`"; fi") $repo $block $inactive
Assert-Guard 'bash: | corta el segmento después de git commit' (Bash "git commit --dry-run | bash -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: salto de línea corta el segmento después de git commit' (Bash "git commit -a`nbash -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
# Una ruta a git entre comillas solo se lee como git si es una cadena completa: el reemplazo no puede empezar en una
# comilla de cierre y comerse un ; de afuera.
Assert-Guard 'bash: ruta a git entre comillas que no es una cadena completa' (Bash "git commit -m `"A`"; bash --rcfile /usr/bin/git`"`" -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
# En bash, una llave suelta o un metacarácter escapado (\;) no terminan el comando: el git que sigue son argumentos.
Assert-Guard 'bash: llave suelta antes de git commit -m' (Bash "sh -c 'eval `"`$4`"' { git commit -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: \; antes de git commit -m' (Bash "sh -c 'eval `"`$5`"' x \; git commit -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
# Con \\ al final de la línea, bash lee una barra literal y el salto de línea sigue separando comandos.
Assert-Guard 'bash: \\ al final de la línea antes de bash -c -am' (Bash "git commit -m x \\`nbash -c -am `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
# \ + CRLF no es continuación en bash (escapa el \r), y \ + salto de línea no lo es en PowerShell.
Assert-Guard 'bash: \ + CRLF antes de bash -c -am' (Bash "git commit --dry-run \`r`nbash -c -am `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'PowerShell: \ + salto de línea antes de bash -c -am' (PowerShell "git commit --dry-run \`nbash -c -am `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
# Dentro de $(…), bash acepta el cierre del heredoc seguido de ) en la misma línea (EOF)).
Assert-Guard 'bash: heredoc de -m cerrado con EOF) y otro mensaje después' (Bash "git commit -m `"`$(cat <<'EOF'`nuno`nEOF)`" && git -C '$hooked' push origin HEAD && git -C '$hooked' commit -m `"`$(cat <<'EOF'`ndos`nEOF`n)`"") $repo $block $inactive
# Con \ al final de la cabecera, bash une la línea siguiente al comando y el cuerpo empieza después: no se quita.
Assert-Guard 'bash: cabecera de heredoc terminada en \' (Bash "cat > /tmp/f <<'EOF' \`n&& git -C '$hooked' push origin HEAD`nhola`nEOF") $repo $block $inactive
Assert-Guard 'bash: cabecera de heredoc sin \ se sigue quitando' (Bash "cat > /tmp/f <<'EOF'`ngit -C '$hooked' push origin HEAD`nEOF") $repo $allow
# Con \ al final de la línea anterior, cat queda como argumento de otro comando, que es el que consume el cuerpo.
Assert-Guard 'bash: línea anterior a la cabecera terminada en \' (Bash "sh -s \`ncat > /tmp/f <<'EOF'`ngit -C '$hooked' push origin HEAD`nEOF") $repo $block $inactive
Assert-Guard 'bash: línea anterior sin \ y heredoc de cat a archivo se sigue quitando' (Bash "sh -s`ncat > /tmp/f <<'EOF'`ngit -C '$hooked' push origin HEAD`nEOF") $repo $allow
# Dos heredocs en la cabecera: bash lee primero el cuerpo del primero (sin comillas, se expande).
Assert-Guard 'bash: heredoc sin comillas antes de uno con comillas en la misma cabecera' (Bash "cat <<A <<'B' > /tmp/x`n`$(git -C '$hooked' push origin HEAD)`nA`ntexto`nB") $repo $block $inactive
# La cabecera dentro de una cadena doble de varias líneas o del cuerpo de un heredoc sin comillas no es un comando.
Assert-Guard 'bash: cabecera de heredoc dentro de una cadena doble' (Bash "x=`"`ncat >/dev/null <<'A'`n`$(git -C '$hooked' push origin HEAD)`nA`n`"") $repo $block $inactive
Assert-Guard 'bash: cabecera de heredoc dentro de un heredoc sin comillas' (Bash "cat <<Z`ncat >/dev/null <<'A'`n`$(git -C '$hooked' push origin HEAD)`nA`nZ") $repo $block $inactive
Assert-Guard 'bash: cabecera de heredoc dentro de una cadena simple de varias líneas' (Bash "echo 'x`ncat > /tmp/f <<'EOF' ''`ngit -C '$hooked' push origin HEAD`nEOF") $repo $block $inactive
Assert-Guard 'bash: cadena simple cerrada en la línea anterior y heredoc de cat se sigue quitando' (Bash "echo 'a b'`ncat > /tmp/f <<'EOF'`ngit -C '$hooked' push origin HEAD`nEOF") $repo $allow
Assert-Guard 'bash: \'' antes de la cabecera del heredoc' (Bash "echo \'a 'b`ncat > /tmp/f <<'EOF'`n'; git -C '$hooked' push origin HEAD`nEOF") $repo $block $inactive
Assert-Guard 'bash: $''…\''…'' antes de la cabecera del heredoc' (Bash "echo `$'it\'s`ncat > /tmp/f <<'EOF'`n'; git -C '$hooked' push origin HEAD`nEOF") $repo $block $inactive
Assert-Guard 'bash: comentario con apóstrofo antes de la cabecera del heredoc' (Bash "echo hola # it's`necho 'b`ncat > /tmp/f <<'EOF'`n'; git -C '$hooked' push origin HEAD`nEOF") $repo $block $inactive
# Con CRLF, bash cierra el heredoc en EOF\r; la guarda no quita ningún cuerpo si el comando trae \r.
Assert-Guard 'bash: dos heredocs con CRLF y un commit en medio' (Bash "cat > a.txt <<'EOF'`r`nx`r`nEOF`r`ngit -C '$hooked' commit -am y`r`ncat > b.txt <<'EOF'`r`nz`r`nEOF") $repo $block $inactive
# Un (( abierto en una línea anterior lee la cabecera como parte de una expresión aritmética.
Assert-Guard 'bash: (( abierto antes de la cabecera del heredoc' (Bash "(( 1 +`ncat > /tmp/f <<'EOF'`n)); git -C '$hooked' push origin HEAD`nEOF") $repo $block $inactive
# Una comilla abierta en la cabecera después de la etiqueta lleva el comando a la línea siguiente.
Assert-Guard 'bash: comilla simple abierta en la cabecera después de la etiqueta' (Bash "cat > /tmp/f <<'EOF' 'x`n' ; git -C '$hooked' commit -m y`nEOF") $repo $block $inactive
Assert-Guard 'bash: comilla doble abierta en la cabecera después de la etiqueta' (Bash "cat > /tmp/f <<'EOF' `"x`n`" ; git -C '$hooked' commit -m y`nEOF") $repo $block $inactive
# Lado que permite de las opciones globales sin valor o con = opcional.
Assert-Guard 'bash: git -P commit -m con cd se sigue tapando' (Bash "git -P commit -m 'usa cd al inicio'") $repo $allow
Assert-Guard 'bash: git --bare commit -m con cd se sigue tapando' (Bash "git --bare commit -m 'usa cd al inicio'") $repo $allow
Assert-Guard 'bash: git --literal-pathspecs commit -m con cd se sigue tapando' (Bash "git --literal-pathspecs commit -m 'usa cd al inicio'") $repo $allow
Assert-Guard 'bash: git --exec-path=/usr/lib/git-core commit -m con cd se sigue tapando' (Bash "git --exec-path=/usr/lib/git-core commit -m 'usa cd al inicio'") $repo $allow
# >& es una redirección, no un separador (este caso lo cubre la regla del texto de antes).
Assert-Guard 'bash: >&git -c > commit -am' (Bash "bash -c >&git -c > commit -am `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: >&git commit -am (solo la regla del >&)' (Bash "sh -c 'eval `"`$2`"' >&git commit -am `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: >|git … commit -c -am' (Bash "bash >|git --rcfile commit -c -am `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: >|git commit -am (solo la regla del >|)' (Bash "sh -c 'eval `"`$2`"' >|git commit -am `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
# Una redirección no es el valor de una opción global: con git -c >x commit, bash no da «commit» como subcomando.
Assert-Guard 'bash: git -c >x commit -am no cuenta como git commit' (Bash "git -c >/tmp/o commit -am 'usa cd al inicio'") $repo $block $unresolved
# -c y -C siempre llevan su valor: la clave de configuración (commit.gpgsign) no es el subcomando.
Assert-Guard 'bash: git -c commit.x submodule foreach bash -c -m' (Bash "git -c commit.gpgsign=false submodule foreach bash -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: git -c commit.gpgsign=false commit -m con cd en el mensaje se sigue tapando' (Bash "git -c commit.gpgsign=false commit -m 'usa cd al inicio'") $repo $allow
# Las opciones globales con valor separado (--namespace, --git-dir, --work-tree, --config-env…) lo consumen siempre.
Assert-Guard 'bash: git --namespace commit submodule foreach bash -c -m' (Bash "git --namespace commit submodule foreach bash -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: git --namespace x commit -m con cd en el mensaje se sigue tapando' (Bash "git --namespace x commit -m 'usa cd al inicio'") $repo $allow
Assert-Guard 'bash: git --shallow-file commit submodule foreach bash -c -am' (Bash "git --shallow-file commit submodule foreach bash -c -am `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
# Una opción global desconocida no se adivina: el mensaje no se tapa (falla cerrado).
Assert-Guard 'bash: git con una opción global desconocida antes de commit -m no tapa' (Bash "git --opcion-futura commit submodule foreach bash -c -m `"git -C '$hooked' push origin HEAD`"") $repo $block $inactive
Assert-Guard 'bash: git --no-pager commit -m con cd en el mensaje se sigue tapando' (Bash "git --no-pager commit -m 'usa cd al inicio'") $repo $allow
# Un salto de línea entre -m y su argumento termina el comando en bash: lo de la línea siguiente no es el mensaje.
Assert-Guard 'bash: -m al final de la línea y "cd" en la siguiente' (Bash "git commit -m`n`"cd`" '$hooked' && git push origin HEAD") $repo $block $unresolved
# En bash, un $ entre comillas dobles que no es una variable simple (${x@P}, $[…]) puede ejecutar código: no se tapa.
Assert-Guard 'bash: ${x@P} arma y ejecuta una sustitución en el mensaje' (Bash "git commit -am `"`${x:=`${y:-`$}(git -C '$hooked' push origin HEAD)}`${x@P}`"") $repo $block $inactive
Assert-Guard 'bash: $HOME en un mensaje con cd se sigue tapando' (Bash "git commit -m `"usa cd al inicio en `$HOME`"") $repo $allow
# %cd (fecha del committer en --format) es parte de otra palabra, no un cd.
Assert-Guard 'bash: --format con %cd no es un cd' (Bash "git log -1 --format='%H %cd' && git commit -m m") $repo $allow
Assert-Guard 'PowerShell: --format=%cd no es un cd' (PowerShell "git log -1 --format=%cd ; git commit -m m") $repo $allow
Assert-Guard 'bash: -m al final de la línea y git -C en la siguiente' (Bash "git commit -m`n'git' -C '$hooked' push origin HEAD") $repo $block $inactive
Assert-Guard 'bash: git commit con cd en el mensaje y >| después se sigue tapando' (Bash "git commit -m 'usa cd al inicio' >|/tmp/salida") $repo $allow
Assert-Guard 'bash: redirección 2>&1 después del commit con cd en el mensaje se sigue tapando' (Bash "git commit -m 'usa cd al inicio' 2>&1") $repo $allow
# Lado que permite de la gramática positiva: cada subcomando y forma combinada, con cd en el mensaje.
Assert-Guard 'git merge -m con cd en el mensaje se tapa' (Bash "git merge --no-ff feature -m 'usa cd al inicio'") $repo $allow
Assert-Guard 'git commit -vm con cd en el mensaje se tapa' (Bash "git commit -vm 'usa cd al inicio'") $repo $allow
Assert-Guard 'git commit -qm con cd en el mensaje se tapa' (Bash "git commit -qm 'usa cd al inicio'") $repo $allow
Assert-Guard 'git stash push -m con cd en el mensaje se tapa' (Bash "git stash push -m 'usa cd al inicio' && git commit -m x") $repo $allow
Assert-Guard 'git notes add -m con cd en el mensaje se tapa' (Bash "git notes add -m 'usa cd al inicio' && git commit -m x") $repo $allow
Assert-Guard 'gh issue create --body con cd en el cuerpo se tapa' (Bash "gh issue create --title x --body 'usa cd al inicio' && git commit -m x") $repo $allow
Assert-Guard 'gh release create --notes con cd en las notas se tapa' (Bash "gh release create v1 --notes 'usa cd al inicio' && git commit -m x") $repo $allow
# En PowerShell, { y } cortan el segmento: el -m del else es de bash, no del git commit del if.
Assert-Guard 'PowerShell: } else { corta el segmento después de git commit' (PowerShell "if (`$true) { git commit -a } else { bash -c -m `"git -C '$hooked' push origin HEAD`" }") $repo $block $inactive
# $x = git … es una asignación solo en PowerShell; en bash, el comando es el valor de $x (eval, por ejemplo).
Assert-Guard 'bash: $x = git commit -m no es git' (Bash "x=eval; `$x = git commit -m `"x || git -C '$hooked' push origin HEAD`"") $repo $block $inactive
# Falso positivo conocido y a propósito: un # u otro carácter fuera de la lista en un mensaje anterior deja sin tapar
# los siguientes (vaciar las cadenas anteriores exigiría un análisis léxico por shell). Falla cerrado.
Assert-Guard 'bash: segundo -m después de un título con (#25) bloquea (falso positivo conocido)' (Bash 'git commit -m "fix(guarda): x (#25)" -m "RH ve un cd en if"') $repo $block $unresolved
Assert-Guard 'PowerShell: segundo -m después de un título con (#25) bloquea (falso positivo conocido)' (PowerShell 'git commit -m "fix(guarda): x (#25)" -m "RH ve un cd en if"') $repo $block $unresolved
Assert-Guard 'bash: segundo -m después de un título con #, ¿ y «» bloquea (falso positivo conocido)' (Bash "git commit -m 'fix: x (#25) ¿y «esto»?' -m 'usa cd al inicio'") $repo $block $unresolved
Assert-Guard 'bash: # fuera de comillas antes del mensaje sigue sin taparse' (Bash "git status # it's`ngit commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
# Un apóstrofo dentro de una cadena doble no abre otra cadena que esconda un # de afuera.
Assert-Guard 'bash: apóstrofo dentro de una cadena doble con $ y # después' (Bash "echo `"it's `$x`" # it's`necho '; git commit x -m ' ; git -C '$hooked' push origin HEAD ; echo 'y'") $repo $block $inactive
Assert-Guard 'PowerShell: apóstrofo dentro de una cadena doble con $ y # después' (PowerShell "echo `"it's `$x`" # it's`necho '; git commit x -m ' ; git -C '$hooked' push origin HEAD ; echo 'y'") $repo $block $inactive
# En PowerShell, la comilla tipográfica de cierre simple cierra una cadena '…' y la doble una "…": dentro de una cadena ASCII anterior tampoco se tapa.
$rsq = [char]0x2019; $rdq = [char]0x201D
Assert-Guard 'PowerShell: comilla tipográfica simple dentro de una cadena simple anterior' (PowerShell "Write-Host 'x$rsq ; git commit -m 'a; git tag -m ' ; git -C '$hooked' push origin HEAD ; echo 'z'") $repo $block $inactive
Assert-Guard 'PowerShell: comilla tipográfica doble dentro de una cadena doble anterior' (PowerShell "Write-Host `"x$rdq ; git commit -m `"a; git tag -m `" ; git -C '$hooked' push origin HEAD ; echo `"z`"") $repo $block $inactive
Assert-Guard 'bash: acento grave con comillas anidadas antes de -m' (Bash "v=`"``echo `"it's`"```"; echo '; git commit -m ' && git -C '$hooked' push origin HEAD && echo 'z'") $repo $block $inactive
Assert-Guard 'PowerShell: comilla escapada con acento grave antes de -m' (PowerShell "git commit ``' '; git commit -m ' ; git -C '$hooked' push origin HEAD ; echo ' '") $repo $block $inactive
Assert-Guard 'PowerShell: variable con llaves y apóstrofo antes de -m' (PowerShell "`${a'} = 1; echo '; git commit -m '; git -C '$hooked' push origin HEAD; echo 'z'") $repo $block $inactive
Assert-Guard 'PowerShell: --% antes de -m' (PowerShell "git commit --% -m '`ngit -C '$hooked' push origin HEAD`ngit commit --% '") $repo $block $inactive
Assert-Guard 'PowerShell: mensaje con cd sin comentario ni here-string antes se sigue tapando' (PowerShell "git status; git commit -m 'usa cd al inicio'") $repo $allow
# El here-string de PowerShell y el heredoc de git commit -F - no se tapan: un cd mencionado ahí bloquea
# (falso positivo conocido, documentado en CLAUDE.md), y ningún comando escondido detrás de su cierre pasa.
Assert-Guard 'PowerShell: here-string literal en -m con cd' (PowerShell "git commit -m @'`nfix(guarda): RH ve un cd en el brazo de un case`n'@") $repo $block $unresolved
Assert-Guard 'PowerShell: here-string doble en -m con cd' (PowerShell "git commit -m @`"`nfix(guarda): RH ve un cd en el brazo de un case`n`"@") $repo $block $unresolved
Assert-Guard 'PowerShell: here-string doble con $(cd …) se revisa' (PowerShell "git commit -m @`"`n`$(cd '$hooked'; git push origin HEAD)`n`"@") $repo $block $unresolved
Assert-Guard 'PowerShell: comando después del here-string se revisa' (PowerShell "git commit -m @'`nmensaje`n'@; cd '$hooked'; git push origin HEAD") $repo $block $unresolved
# Regresiones de la máscara que se quitó en fd465ed: un comando detrás del cierre de un here-string o de un heredoc,
# de una continuación unida o de otro heredoc abierto se sigue revisando, y el heredoc de -m "$(cat …)" no se tapa
# si su etiqueta aparece en el cuerpo.
Assert-Guard 'PowerShell: acento grave al final del mensaje y otro here-string después' (PowerShell "git commit -m @'`nfix(guarda): corrige el caso de ``push```n'@`ngit -C '$hooked' push origin HEAD`ngh pr comment 32 --body @'`nCorregido.`n'@") $repo $block $inactive
Assert-Guard 'otro heredoc antes de -F - en la misma línea' (Bash "bash <<'A' && git commit -F - <<'B'`ncd '$hooked' && git push origin HEAD`nA`nmensaje`nB") $repo $block $unresolved
Assert-Guard 'continuación antes del cierre del heredoc de -F -' (Bash "git commit -F - <<'EOF'`nmensaje \`nEOF`ncd '$hooked' && git push origin HEAD`ngit commit -F - <<'EOF'`notro`nEOF") $repo $block $unresolved
Assert-Guard 'heredoc abierto en una línea anterior a -F -' (Bash "grep -c x <<'A'`ngit commit -F - <<'B'`nA`ncd '$hooked' && git push origin HEAD`nB") $repo $block $unresolved
Assert-Guard 'continuación antes del cierre del heredoc de -F - con -m después' (Bash "git commit -F - <<'EOF'`nruta C:\repo\`nEOF`ncd '$hooked' && git commit -m `"`$(cat <<'EOF'`nx`nEOF`n)`"") $repo $block $unresolved
Assert-Guard 'continuación antes del cierre del heredoc de -m "$(cat …)"' (Bash "git commit -m `"`$(cat <<'EOF'`nmsg \`nEOF`ncd '$hooked' && git push origin HEAD`nEOF`n)`"") $repo $block $unresolved
Assert-Guard 'heredoc de -m "$(cat …)" con cd en el cuerpo se sigue tapando' (Bash "git commit -m `"`$(cat <<'EOF'`nfix: usa cd al inicio`nEOF`n)`"") $repo $allow
Assert-Guard 'PowerShell: el comando después del cierre real se revisa' (PowerShell "git commit -m @'`nmensaje '@; cd x`n'@; cd '$hooked'; git push origin HEAD") $repo $block $unresolved
Assert-Guard 'git commit -F - con el cierre del heredoc sangrado se revisa' (Bash "git commit -F - <<'EOF'`nmensaje`n  EOF`ncd '$hooked' && git push origin HEAD") $repo $block $unresolved
Assert-Guard 'git commit -F - con heredoc entre comillas y cd' (Bash "git commit -F - <<'EOF'`nfix(guarda): RH ve un cd en el brazo de un case`nEOF") $repo $block $unresolved
Assert-Guard 'git commit -F - con heredoc sin comillas se revisa' (Bash "git commit -F - <<EOF`n`$(cd '$hooked' && git push origin HEAD)`nEOF") $repo $block $unresolved
Assert-Guard 'git commit -F - con un cd en la línea del heredoc' (Bash "git commit -F - <<'EOF' && cd '$hooked' && git push origin HEAD`nmensaje`nEOF") $repo $block $unresolved
Assert-Guard 'bash -F - con heredoc no es un mensaje de git' (Bash "bash -s -F - <<'EOF'`ncd '$hooked' && git push origin HEAD`nEOF") $repo $block $unresolved
# -m, -b y -t sueltos son mensajes solo de git o gh: con bash -c, la cadena se ejecuta.
Assert-Guard 'bash -c -m no es un mensaje'     (Bash "bash -c -m `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'bash -c -t no es un mensaje'     (Bash "bash -c -t `"cd '$hooked' && git push origin HEAD`"") $repo $block $unresolved
Assert-Guard 'gh pr create --body con cd es texto' (Bash "gh pr create --title x --body `"usa cd al inicio`" && git push origin HEAD") $repo $allow
# Lo que sigue a la etiqueta en la línea del heredoc se ejecuta.
Assert-Guard 'heredoc con comandos después de la etiqueta en -m' (Bash "git commit -m `"`$(cat <<'EOF' && cd '$hooked' && git push origin HEAD`nmsg`nEOF`n)`"") $repo $block $unresolved
# Las formas de saltarse un alias (\cd, "cd", 'cd') y una redirección pegada (cd>/dev/null) también son cd.
Assert-Guard 'bash: \cd a mitad del comando'   (Bash "git status; \cd '$hooked' && git push origin HEAD") $repo $block $unresolved
Assert-Guard 'bash: "cd" entre comillas'       (Bash "git status; `"cd`" '$hooked' && git push origin HEAD") $repo $block $unresolved
Assert-Guard "bash: 'cd' entre comillas simples" (Bash "git status; 'cd' '$hooked' && git push origin HEAD") $repo $block $unresolved
Assert-Guard 'bash: cd con la salida redirigida pegada' (Bash "git status; cd>/dev/null '$hooked' && git commit -m m") $repo $block $unresolved
Assert-Guard 'bash: pushd con la salida redirigida pegada' (Bash "git status; pushd>/dev/null '$hooked' && git push origin HEAD") $repo $block $unresolved
Assert-Guard 'bash: un archivo llamado cd.log no es un cd' (Bash "git add cd.log && git commit -m m") $repo $allow
Assert-Guard 'git commit -am con cd en el mensaje, con -C' (Bash "git -C '$repo' commit -am `"usa cd al inicio`"") $repo $allow
Assert-Guard 'git tag -am con cd en el mensaje' (Bash "git tag -am `"cd en la nota`" v1 && git push origin v1") $repo $allow
# Controles: cd dentro de un mensaje tapado, dentro de una ruta o como parte de una palabra no es cd.
Assert-Guard 'cd dentro del mensaje de un commit' (Bash 'git commit -m "usa cd al inicio"') $repo $allow
Assert-Guard 'cd dentro de una ruta'           (Bash "git add src/cd/x.cs && git commit -m m") $repo $allow
Assert-Guard 'palabra que contiene cd'         (Bash "npx cdk-lint && git commit -m m") $repo $allow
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
Assert-Guard 'R4 editar los hooks de git'      (Edit (Join-Path $factory '.githooks/pre-push')) $factory $block
Assert-Guard 'R4 leer un workflow'             (Bash 'cat .github/workflows/ci.yml') $factory $allow
Assert-Guard 'R4 python sobre CODEOWNERS'      (Bash "python3 -c `"open('CODEOWNERS','w').write('')`"") $factory $block
Assert-Guard 'R4 perl -pi sobre CLAUDE.md'     (Bash "perl -pi -e 's/a/b/' CLAUDE.md") $factory $block
Assert-Guard 'R4 node sobre .mcp.json'         (Bash "node -e `"require('fs').writeFileSync('.mcp.json','{}')`"") $factory $block
Assert-Guard 'R4 workflow con barras invertidas' (@{ tool_name = 'PowerShell'; tool_input = @{ command = 'Set-Content .github\workflows\deploy.yml x' } }) $factory $block
Assert-Guard 'R4 borrar todo .github'         (Bash 'rm -rf .github') $factory $block
Assert-Guard 'R4 git rm de .github'           (Bash 'git rm -r .github/') $factory $block
Assert-Guard 'R4 listar .github'              (Bash 'ls .github') $factory $allow
$sub = Join-Path $factory 'src'
New-Item -ItemType Directory $sub | Out-Null
Assert-Guard 'R4 editar un workflow desde un subdirectorio' (Edit (Join-Path $factory '.github/workflows/ci.yml')) $sub $block

# Falla cerrado
$script:count++
$env:CLAUDE_PROJECT_DIR = $repo
$null = 'esto no es json' | & $pwsh -NoProfile -NonInteractive -File $guard 2>&1
if ($LASTEXITCODE -eq 2) { Write-Host 'ok   Falla cerrado con entrada inválida' }
else { $failures++; Write-Host "FAIL Falla cerrado con entrada inválida (obtenido $LASTEXITCODE)" }

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
