# Pruebas de la guarda de la fábrica (.claude/hooks/guard.ps1).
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

function Assert-Guard([string] $name, [hashtable] $event, [string] $dir, [int] $expected) {
    $script:count++
    $actual = Invoke-Guard $event $dir
    # Un bloqueo tiene que venir de una regla, no del error interno que también sale con 2.
    $byRule = $actual -ne 2 -or $script:lastOutput -match 'Bloqueado por la guarda'
    if ($actual -eq $expected -and $byRule) { Write-Host "ok   $name" }
    else { $script:failures++; Write-Host "FAIL $name (esperado $expected, obtenido $actual) $script:lastOutput" }
}

function Bash([string] $command) { @{ tool_name = 'Bash'; tool_input = @{ command = $command } } }
function Edit([string] $path) { @{ tool_name = 'Edit'; tool_input = @{ file_path = $path; old_string = 'a'; new_string = 'b' } } }

$block = 2
$allow = 0

# R1 · push a main
$repo = New-Repo 'feature'
Assert-Guard 'R1 push explícito a main'        (Bash 'git push origin main') $repo $block
Assert-Guard 'R1 push HEAD:main'               (Bash 'git push origin HEAD:main') $repo $block
Assert-Guard 'R1 push forzado +x:refs/heads/main' (Bash 'git push origin +feature:refs/heads/main') $repo $block
Assert-Guard 'R1 push a master'                (Bash 'git push -u origin master') $repo $block
Assert-Guard 'R1 push --all'                   (Bash 'git push --all origin') $repo $block
Assert-Guard 'R1 push encadenado'              (Bash 'git add . && git commit -m x && git push origin main') $repo $block
Assert-Guard 'R1 push a una rama de trabajo'   (Bash 'git push -u origin claude/tarea-1') $repo $allow
Assert-Guard 'R1 push sin refspec fuera de main' (Bash 'git push') $repo $allow
Assert-Guard 'R1 rama que contiene main en el nombre' (Bash 'git push origin feature/main-menu') $repo $allow
$onMain = New-Repo 'main'
Assert-Guard 'R1 push sin refspec estando en main' (Bash 'git push') $onMain $block
Assert-Guard 'R1 push solo con remoto estando en main' (Bash 'git push origin') $onMain $block
Assert-Guard 'R1 push de HEAD estando en main' (Bash 'git push -u origin HEAD') $onMain $block
Assert-Guard 'R1 push de @ estando en main'    (Bash 'git push origin @') $onMain $block
Assert-Guard 'R1 push de HEAD fuera de main'   (Bash 'git push -u origin HEAD') $repo $allow
Assert-Guard 'R1 refspec entre comillas dobles' (Bash 'git push origin "main"') $repo $block
Assert-Guard 'R1 refspec entre comillas simples' (Bash "git push origin 'HEAD:main'") $repo $block
Assert-Guard 'R1 continuación de línea'        (Bash "git push origin \`nmain") $repo $block
Assert-Guard 'R1 mover main por la API'        (Bash 'gh api -X PATCH repos/o/r/git/refs/heads/main -f sha=abc') $repo $block
# Worktree en main: la rama se toma del directorio actual, no del proyecto.
$script:projectDir = $repo
Assert-Guard 'R1 push sin refspec desde un worktree en main' (Bash 'git push') $onMain $block
$script:projectDir = $null

# R2 · secretos
$token = 'sk' + '-ant-' + ('A' * 40)
$repo2 = New-Repo
Assert-Guard 'R2 git add .env'                 (Bash 'git add .env') $repo2 $block
Assert-Guard 'R2 git add de un .dpapi'         (Bash 'git add secrets/claude-token.dpapi') $repo2 $block
Assert-Guard 'R2 git add de .env.example'      (Bash 'git add .env.example') $repo2 $allow
Set-Content (Join-Path $repo2 'app.pfx') 'x'
git -C $repo2 add app.pfx
Assert-Guard 'R2 commit con un .pfx preparado' (Bash 'git commit -m x') $repo2 $block
git -C $repo2 reset -q
Remove-Item (Join-Path $repo2 'app.pfx')
Set-Content (Join-Path $repo2 'config.cs') "var k = `"$token`";"
git -C $repo2 add config.cs
Assert-Guard 'R2 commit con un token en el contenido' (Bash 'git commit -m x') $repo2 $block
git -C $repo2 reset -q
Remove-Item (Join-Path $repo2 'config.cs')
Set-Content (Join-Path $repo2 'README.md') $token
Assert-Guard 'R2 commit -am con un token sin preparar' (Bash 'git commit -am x') $repo2 $block
git -C $repo2 checkout -q README.md
$key = '-----BEGIN ' + 'RSA PRIVATE KEY-----'
Set-Content (Join-Path $repo2 'k.txt') $key
git -C $repo2 add k.txt
Assert-Guard 'R2 commit con una clave privada' (Bash 'git commit -m x') $repo2 $block
git -C $repo2 reset -q
Remove-Item (Join-Path $repo2 'k.txt')
Set-Content (Join-Path $repo2 'ok.cs') 'var x = 1;'
git -C $repo2 add ok.cs
Assert-Guard 'R2 commit normal'                (Bash 'git commit -m x') $repo2 $allow
Set-Content (Join-Path $repo2 'README.md') 'cambio normal'
Assert-Guard 'R2 commit -am normal'            (Bash 'git commit -am x') $repo2 $allow
git -C $repo2 checkout -q README.md
git -C $repo2 reset -q
Remove-Item (Join-Path $repo2 'ok.cs')
Set-Content (Join-Path $repo2 '.env') 'X=1'
Assert-Guard 'R2 add -A y commit con un .env nuevo' (Bash 'git add -A && git commit -m x') $repo2 $block
Remove-Item -Force (Join-Path $repo2 '.env')
$outer = Split-Path $repo2 -Parent
Set-Content (Join-Path $repo2 'nuevo.cs') "var k = `"$token`";"
Assert-Guard 'R2 add . y commit con un token nuevo' (Bash 'git add . && git commit -m x') $repo2 $block
git -C $repo2 add nuevo.cs
Assert-Guard 'R2 commit con git -c'            (Bash 'git -c core.editor=true commit -m x') $repo2 $block
Assert-Guard 'R2 commit con git -c entre comillas' (Bash 'git -c user.name="A B" commit -m x') $repo2 $block
Assert-Guard 'R2 commit con git -P'            (Bash 'git -P commit -m x') $repo2 $block
Assert-Guard 'R2 commit con --git-dir'         (Bash 'git --git-dir /otro/.git commit -m x') $repo $block
git -C $repo2 reset -q
Remove-Item (Join-Path $repo2 'nuevo.cs')
Set-Content (Join-Path $repo2 'README.md') $token
Assert-Guard 'R2 commit con ruta sin git add'  (Bash 'git commit -m x README.md') $repo2 $block
git -C $repo2 checkout -q README.md
$spaced = Join-Path $outer ('con espacio ' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $spaced | Out-Null
git -C $spaced init -q
Set-Content (Join-Path $spaced 'z.pfx') 'x'
git -C $spaced add z.pfx
Assert-Guard 'R2 commit con git -C y espacios' (Bash "git -C `"$spaced`" commit -m x") $outer $block
Remove-Item -Recurse -Force $spaced
Set-Content (Join-Path $repo2 'x.pfx') 'x'
git -C $repo2 add x.pfx
Assert-Guard 'R2 commit con git -C <ruta>'     (Bash "git -C $repo2 commit -m x") $outer $block
git -C $repo2 reset -q
Remove-Item (Join-Path $repo2 'x.pfx')
# Worktree con un secreto preparado: el índice que se revisa es el del directorio actual.
Set-Content (Join-Path $repo2 'w.key') 'x'
git -C $repo2 add w.key
$script:projectDir = $repo
Assert-Guard 'R2 commit desde un worktree con un secreto' (Bash 'git commit -m x') $repo2 $block
$script:projectDir = $null
git -C $repo2 reset -q
Remove-Item (Join-Path $repo2 'w.key')
# Cada patrón de contenido y varios nombres de archivo.
$samples = @{
    'GitHub ghp_'         = 'ghp' + '_' + ('a' * 36)
    'GitHub github_pat_'  = 'github' + '_pat_' + ('a' * 40)
    'AWS AKIA'            = 'AKIA' + ('B' * 16)
    'Azure AccountKey'    = 'Account' + 'Key=' + ('c' * 44)
}
foreach ($k in $samples.Keys) {
    Set-Content (Join-Path $repo2 'p.txt') $samples[$k]
    git -C $repo2 add p.txt
    Assert-Guard "R2 commit con un token $k" (Bash 'git commit -m x') $repo2 $block
    git -C $repo2 reset -q
    Remove-Item (Join-Path $repo2 'p.txt')
}
foreach ($n in @('.env.production', 'id_rsa', 'credentials.json', 'secrets.json', 'cert.p12', 'site.publishsettings', 'tls.key')) {
    Assert-Guard "R2 git add de $n" (Bash "git add $n") $repo2 $block
}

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
Assert-Guard 'R3 escribir código por la API'   (Bash 'gh api -X PUT repos/o/r/contents/src/App.cs -f message=x -f content=eA==') $repo $allow
Assert-Guard 'R3 merge squash normal'          (Bash 'gh api -X PUT repos/o/r/pulls/5/merge -f merge_method=squash') $repo $allow

# Heredocs: su cuerpo es texto, salvo que se pase a un shell
Assert-Guard 'Heredoc a un archivo con texto que menciona --admin' (Bash "cat > body.md <<'EOF'`nNo usar gh pr merge 5 --admin ni git push origin main.`nEOF`ngh api repos/o/r/pulls -F body=@body.md") $repo $allow
Assert-Guard 'Heredoc pasado a bash con un push a main' (Bash "bash <<'EOF'`ngit push origin main`nEOF") $repo $block
Assert-Guard 'Heredoc por tubería a bash'      (Bash "cat <<'EOF' | bash`ngit push origin main`nEOF") $repo $block
Assert-Guard 'Heredoc en sustitución para sh -c' (Bash "sh -c `"`$(cat <<'EOF'`ngit push origin main`nEOF`n)`"") $repo $block
Assert-Guard 'Heredoc con etiqueta con guion'  (Bash "cat > a.txt <<'EOF-X'`nEOF`ngit push origin main`nEOF-X") $repo $allow
Assert-Guard 'Heredoc con guion: lo que sigue se revisa' (Bash "cat > a.txt <<'EOF-X'`nhola`nEOF-X`ngit push origin main") $repo $block
Assert-Guard 'Heredoc sin comillas: el cuerpo se revisa' (Bash "cat > f <<EOF`n`$(git push origin main)`nEOF") $repo $block
Assert-Guard 'Heredoc con barra en la etiqueta' (Bash "cat > f <<'EOF'\X`nEOF`ngit push origin main`nEOFX") $repo $block
Assert-Guard 'Comando después de un heredoc'   (Bash "cat > a.txt <<'EOF'`nhola`nEOF`ngit push origin main") $repo $block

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
Assert-Guard 'R4 leer un workflow'             (Bash 'cat .github/workflows/ci.yml') $factory $allow
Assert-Guard 'R4 python sobre CODEOWNERS'      (Bash "python3 -c `"open('CODEOWNERS','w').write('')`"") $factory $block
Assert-Guard 'R4 perl -pi sobre CLAUDE.md'     (Bash "perl -pi -e 's/a/b/' CLAUDE.md") $factory $block
Assert-Guard 'R4 node sobre .mcp.json'         (Bash "node -e `"require('fs').writeFileSync('.mcp.json','{}')`"") $factory $block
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
