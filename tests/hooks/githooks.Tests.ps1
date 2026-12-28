# Pruebas de los hooks de git de la fábrica (.githooks/pre-commit y .githooks/pre-push).
# Cada caso hace un commit o un push real en un repositorio temporal con core.hooksPath apuntando a .githooks,
# así que prueba lo que git confirma o empuja de verdad, no el texto de un comando.
# Uso: pwsh -NoProfile -File tests/hooks/githooks.Tests.ps1. Sale con 1 si algún caso falla.
# Los secretos de prueba se arman en tiempo de ejecución para que este archivo no contenga ninguno.

$ErrorActionPreference = 'Stop'
$hooks = (Join-Path $PSScriptRoot '../../.githooks' | Resolve-Path).Path
$failures = 0
$count = 0

function New-HookedRepo([string] $branch = 'feature') {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("githooks-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $dir | Out-Null
    git -C $dir init -q -b $branch
    git -C $dir config user.email 'test@example.invalid'
    git -C $dir config user.name 'test'
    Set-Content (Join-Path $dir '.gitignore') '.env*'
    Set-Content (Join-Path $dir 'README.md') 'x'
    git -C $dir add .gitignore README.md
    git -C $dir commit -q -m init
    git -C $dir config core.hooksPath $hooks
    return $dir
}

function New-Remote([string] $repo) {
    $bare = Join-Path ([IO.Path]::GetTempPath()) ("githooks-remote-" + [guid]::NewGuid().ToString('N'))
    git init -q --bare $bare
    git -C $repo remote add origin $bare
}

# Corre un comando de git y comprueba si git lo aceptó ($true) o un hook lo rechazó ($false).
function Assert-Git([string] $name, [string] $repo, [string[]] $gitArgs, [bool] $expectOk) {
    $script:count++
    $out = (& git -C $repo @gitArgs 2>&1) -join "`n"
    $ok = $LASTEXITCODE -eq 0
    # Un rechazo tiene que venir del hook, no de otro error de git.
    # Ni el error interno del hook ni la falta de pwsh cuentan como un rechazo por regla.
    $byHook = $ok -or ($out -match 'Bloqueado por el hook \S+ \(PLAN-003' -and $out -notmatch 'error interno')
    if ($ok -eq $expectOk -and $byHook) { Write-Host "ok   $name" }
    else { $script:failures++; Write-Host "FAIL $name (esperado $(if ($expectOk) {'aceptado'} else {'rechazado'})) $out" }
}

$token = 'sk' + '-ant-' + ('A' * 40)

# pre-commit · secretos en lo que se va a confirmar
$r = New-HookedRepo
Set-Content (Join-Path $r 'ok.cs') 'var x = 1;'
git -C $r add ok.cs
Assert-Git 'pre-commit permite un commit normal' $r @('commit', '-q', '-m', 'x') $true

Set-Content (Join-Path $r 'config.cs') "var k = `"$token`";"
git -C $r add config.cs
Assert-Git 'pre-commit rechaza un token preparado' $r @('commit', '-q', '-m', 'x') $false
git -C $r reset -q; Remove-Item (Join-Path $r 'config.cs')

Set-Content (Join-Path $r '.env') 'X=1'
git -C $r add -f -A
Assert-Git 'pre-commit rechaza un .env agregado con add -f -A' $r @('commit', '-q', '-m', 'x') $false
git -C $r reset -q; Remove-Item -Force (Join-Path $r '.env')

Set-Content (Join-Path $r '.env.example') 'X='
git -C $r add -f .env.example
Assert-Git 'pre-commit permite .env.example' $r @('commit', '-q', '-m', 'x') $true

# Rutas con caracteres no ASCII: git las pone entre comillas salvo con -z o core.quotePath=false.
$sub = Join-Path $r 'producción'
New-Item -ItemType Directory $sub | Out-Null
Set-Content (Join-Path $sub 'app.pfx') 'x'
git -C $r add -f 'producción/app.pfx'
Assert-Git 'pre-commit rechaza un secreto en una ruta no ASCII' $r @('commit', '-q', '-m', 'x') $false
git -C $r reset -q; Remove-Item -Recurse -Force $sub

Set-Content (Join-Path $r 'README.md') $token
Assert-Git 'pre-commit rechaza commit -a con un token sin preparar' $r @('commit', '-q', '-a', '-m', 'x') $false
Assert-Git 'pre-commit rechaza commit con la ruta sin git add' $r @('commit', '-q', '-m', 'x', 'README.md') $false
git -C $r checkout -q README.md

$samples = @{
    'ghp_'       = 'ghp' + '_' + ('a' * 36)
    'github_pat_' = 'github' + '_pat_' + ('a' * 40)
    'AKIA'       = 'AKIA' + ('B' * 16)
    'AccountKey' = 'Account' + 'Key=' + ('c' * 44)
    'clave privada' = '-----BEGIN ' + 'RSA PRIVATE KEY-----'
}
foreach ($k in $samples.Keys) {
    Set-Content (Join-Path $r 'p.txt') $samples[$k]
    git -C $r add p.txt
    Assert-Git "pre-commit rechaza $k" $r @('commit', '-q', '-m', 'x') $false
    git -C $r reset -q; Remove-Item (Join-Path $r 'p.txt')
}
foreach ($n in @('.env.production', 'app.pfx', 'claude-token.dpapi', 'id_rsa', 'credentials.json', 'secrets.json', 'cert.p12', 'site.publishsettings', 'tls.key')) {
    Set-Content (Join-Path $r $n) 'x'
    git -C $r add -f $n
    Assert-Git "pre-commit rechaza el archivo $n" $r @('commit', '-q', '-m', 'x') $false
    git -C $r reset -q; Remove-Item -Force (Join-Path $r $n)
}

# pre-commit desde un worktree: el hook ve el índice de ese worktree
$wt = Join-Path ([IO.Path]::GetTempPath()) ("githooks-wt-" + [guid]::NewGuid().ToString('N'))
git -C $r worktree add -q -b otra $wt
Set-Content (Join-Path $wt 'w.key') 'x'
git -C $wt add w.key
Assert-Git 'pre-commit rechaza un secreto desde un worktree' $wt @('commit', '-q', '-m', 'x') $false

# pre-push · nada llega a main o master del remoto, se escriba como se escriba el push
$p = New-HookedRepo
New-Remote $p
Assert-Git 'pre-push permite una rama de trabajo' $p @('push', '-q', 'origin', 'feature') $true
Assert-Git 'pre-push rechaza HEAD:main' $p @('push', '-q', 'origin', 'HEAD:main') $false
Assert-Git 'pre-push rechaza refs/heads/master' $p @('push', '-q', 'origin', '+feature:refs/heads/master') $false
git -C $p branch -q main
Assert-Git 'pre-push rechaza --all' $p @('push', '-q', '--all', 'origin') $false
Assert-Git 'pre-push rechaza un refspec con comodín' $p @('push', '-q', 'origin', 'refs/heads/*:refs/heads/*') $false
$m = New-HookedRepo 'main'
New-Remote $m
Assert-Git 'pre-push rechaza push -u origin HEAD estando en main' $m @('push', '-q', '-u', 'origin', 'HEAD') $false
Assert-Git 'pre-push rechaza push origin main' $m @('push', '-q', 'origin', 'main') $false
# Borrar main del remoto también es un push a main. El remoto necesita main antes: se prepara con un push
# que no pasa por el hook, fuera de Assert-Git porque no es un caso.
git -C $m push -q --no-verify origin main
if ($LASTEXITCODE -ne 0) { throw 'no se pudo preparar main en el remoto' }
Assert-Git 'pre-push rechaza push origin --delete main' $m @('push', '-q', 'origin', '--delete', 'main') $false
Assert-Git 'pre-push rechaza push origin :main' $m @('push', '-q', 'origin', ':main') $false
$count++
if (git -C $m ls-remote --heads origin main) { Write-Host 'ok   main sigue en el remoto después de los intentos de borrado' }
else { $failures++; Write-Host 'FAIL main ya no está en el remoto después de los intentos de borrado' }

# R2 también en merge (pre-merge-commit) y en am (pre-applypatch). El commit con el secreto se arma en otra
# rama sin pasar por el hook, como llegaría de un remoto.
$g = New-HookedRepo
git -C $g switch -q -c ajena
Set-Content (Join-Path $g 'leak.cs') "var k = `"$token`";"
git -C $g add leak.cs
git -C $g commit -q --no-verify -m 'secreto'
if ($LASTEXITCODE -ne 0) { throw 'no se pudo preparar la rama con el secreto' }
$patch = Join-Path ([IO.Path]::GetTempPath()) ("githooks-patch-" + [guid]::NewGuid().ToString('N') + '.patch')
git -C $g format-patch -1 --stdout | Set-Content $patch
git -C $g switch -q feature
Set-Content (Join-Path $g 'ok.cs') 'var x = 1;'
git -C $g add ok.cs
git -C $g commit -q -m 'avance'
Assert-Git 'pre-merge-commit rechaza un merge que trae un secreto' $g @('merge', '-q', '--no-ff', '--no-edit', 'ajena') $false
git -C $g merge --abort 2>$null
Assert-Git 'pre-applypatch rechaza un parche con un secreto' $g @('am', '-q', $patch) $false
git -C $g am --abort 2>$null
$count++
if (-not (Test-Path (Join-Path $g 'leak.cs'))) { Write-Host 'ok   el secreto no queda en feature después de los rechazos' }
else { $failures++; Write-Host 'FAIL el secreto quedó en el árbol después de los rechazos' }
git -C $g switch -q -c limpia
Set-Content (Join-Path $g 'b.cs') 'var b = 2;'
git -C $g add b.cs
git -C $g commit -q -m 'b'
git -C $g switch -q feature
Assert-Git 'pre-merge-commit permite un merge normal' $g @('merge', '-q', '--no-ff', '--no-edit', 'limpia') $true
# El par que permite de pre-applypatch: un parche limpio se aplica y queda su commit. format-patch -o escribe
# el archivo con git, sin pasar por Set-Content, para que en Windows no cambien los finales de línea.
git -C $g switch -q -c parche
Set-Content (Join-Path $g 'c.cs') 'var c = 3;'
git -C $g add c.cs
git -C $g commit -q -m 'parche limpio'
$patchDir = Join-Path ([IO.Path]::GetTempPath()) ("githooks-am-" + [guid]::NewGuid().ToString('N'))
$cleanAm = @(git -C $g format-patch -1 -o $patchDir)[0]
git -C $g switch -q feature
Assert-Git 'pre-applypatch permite un parche limpio' $g @('am', '-q', $cleanAm) $true
$count++
if ((git -C $g log -1 --format=%s) -eq 'parche limpio' -and (Test-Path (Join-Path $g 'c.cs'))) { Write-Host 'ok   el commit del parche limpio queda en feature' }
else { $failures++; Write-Host 'FAIL el commit del parche limpio no quedó en feature' }

# Fallan cerrado: sin pwsh en el PATH, el hook rechaza. En Windows, git arma su propio PATH para los
# hooks, así que el caso corre solo donde se puede quitar pwsh del PATH sin quitar sh.
if (-not $IsWindows) {
    $gitExe = (Get-Command git).Source
    $emptyPath = Join-Path ([IO.Path]::GetTempPath()) ("githooks-nopath-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $emptyPath | Out-Null
    $f = New-HookedRepo
    New-Remote $f
    Set-Content (Join-Path $f 'ok.cs') 'var x = 1;'
    & $gitExe -C $f add ok.cs
    foreach ($case in @(@{ n = 'pre-commit rechaza sin pwsh'; a = @('commit', '-q', '-m', 'x') }, @{ n = 'pre-push rechaza sin pwsh'; a = @('push', '-q', 'origin', 'feature') })) {
        $script:count++
        $savedPath = $env:PATH
        try { $env:PATH = $emptyPath; $out = (& $gitExe -C $f @($case.a) 2>&1) -join "`n"; $code = $LASTEXITCODE }
        finally { $env:PATH = $savedPath }
        if ($code -ne 0 -and $out -match 'se requiere pwsh') { Write-Host "ok   $($case.n)" }
        else { $script:failures++; Write-Host "FAIL $($case.n) (código $code) $out" }
    }
    # pre-merge-commit y pre-applypatch, en un repositorio aparte con el índice limpio: un merge --no-ff y un
    # parche de am que, con pwsh, pasarían.
    $h = New-HookedRepo
    & $gitExe -C $h switch -q -c otra
    Set-Content (Join-Path $h 'otra.cs') 'var o = 1;'
    & $gitExe -C $h add otra.cs
    & $gitExe -C $h commit -q -m 'otra'
    $cleanPatch = Join-Path ([IO.Path]::GetTempPath()) ("githooks-patch-" + [guid]::NewGuid().ToString('N') + '.patch')
    & $gitExe -C $h format-patch -1 --stdout | Set-Content $cleanPatch
    & $gitExe -C $h switch -q feature
    Set-Content (Join-Path $h 'avance.cs') 'var a = 1;'
    & $gitExe -C $h add avance.cs
    & $gitExe -C $h commit -q -m 'avance'
    if ($LASTEXITCODE -ne 0) { throw 'no se pudo preparar el repositorio de merge y am sin pwsh' }
    $before = (& $gitExe -C $h rev-parse HEAD)
    foreach ($case in @(@{ n = 'pre-merge-commit rechaza sin pwsh'; a = @('merge', '-q', '--no-ff', '--no-edit', 'otra'); undo = @('merge', '--abort') },
                        @{ n = 'pre-applypatch rechaza sin pwsh'; a = @('am', '-q', $cleanPatch); undo = @('am', '--abort') })) {
        $script:count++
        $savedPath = $env:PATH
        try { $env:PATH = $emptyPath; $out = (& $gitExe -C $h @($case.a) 2>&1) -join "`n"; $code = $LASTEXITCODE }
        finally { $env:PATH = $savedPath }
        & $gitExe -C $h @($case.undo) 2>$null
        & $gitExe -C $h reset -q --hard $before
        if ($code -ne 0 -and $out -match 'se requiere pwsh') { Write-Host "ok   $($case.n)" }
        else { $script:failures++; Write-Host "FAIL $($case.n) (código $code) $out" }
    }
}

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
