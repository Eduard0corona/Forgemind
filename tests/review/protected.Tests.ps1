# Pruebas del check de rutas protegidas de la revisión automática (PLAN-003 §5, condición 4; F3).
# CODEOWNERS distingue mayúsculas y no puede expresar variantes como .Claude/ o src/claude.md, que Claude Code carga
# en Windows (NTFS no distingue mayúsculas) como .claude/ y CLAUDE.md. .github/scripts/claude-review-config.sh, que
# el workflow lee de la base, deja el check claude-review en rojo si el árbol de la cabeza del PR tiene:
# - una variante de una ruta protegida: coincide sin distinguir mayúsculas (y sin los puntos y espacios finales que
#   Windows ignora) pero ninguna ruta protegida coincide con la ortografía exacta. Un carácter no ASCII en un nombre
#   que podría ser protegido cuenta como variante: falla cerrado;
# - dos rutas que en Windows serían la misma (colisión de mayúsculas).
# Las rutas protegidas salen de la lista «protected» de la configuración de la base, con la sintaxis de CODEOWNERS
# sin comodines. Uso, desde la raíz del repositorio: pwsh -NoProfile -File tests/review/protected.Tests.ps1
# Requiere bash, jq y git. Sale con 1 si algún caso falla.
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '../..')
$script:count = 0
$script:failures = 0

function Assert-True([string] $name, [bool] $condition, [string] $detail = '') {
    $script:count++
    if ($condition) { Write-Host "ok   $name" }
    else { $script:failures++; Write-Host "FAIL $name $detail" }
}

$configScript = Join-Path $root '.github/scripts/claude-review-config.sh'
$git = (Get-Command git).Source
$protected = '"/.github/workflows/", ".claude/", "CLAUDE.md", "CLAUDE.local.md", ".mcp.json", "/README.md", "/.github/scripts/"'
$common = '"project": "P", "rules": "README.md", "hunt": "h", "report": "r", "blocker": "b", "areas": [{"area": "all", "title": "Todo", "paths": ".", "focus": "f"}]'
$validConfig = '{' + $common + ', "protected": [' + $protected + ']}'

# Escribe un archivo con bash: .NET recorta los espacios finales de los nombres y no podría crear «.claude /».
function Write-RepoFile([string] $dir, [string] $file, [string] $content) {
    & bash -c 'mkdir -p -- "$(dirname -- "$1")" && printf %s "$2" > "$1"' _ (Join-Path $dir $file) $content
}

function Invoke-Commit([string] $dir, [string] $message) {
    & $git -C $dir add -A
    & $git -C $dir -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q --allow-empty -m $message
}

# Crea un repositorio con una base (los archivos de $base) y una cabeza (agrega $add, borra $remove y renombra
# $rename, «origen=destino»), corre el script en la cabeza y revisa el código de salida y lo que dice.
function Invoke-Check([string] $name, [string[]] $base, [string[]] $add, [int] $expected, [string] $mustSay = '',
    [string[]] $remove = @(), [string[]] $rename = @(), [string] $config = $validConfig, [string] $mustNotSay = '') {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('review-prot-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $dir | Out-Null
    & $git -C $dir init -q -b main
    foreach ($f in @('src/a.cs') + $base) { Write-RepoFile $dir $f 'x' }
    Invoke-Commit $dir 'base'
    $baseSha = (& $git -C $dir rev-parse HEAD).Trim()
    foreach ($f in $add) { Write-RepoFile $dir $f 'y' }
    foreach ($f in $remove) { & $git -C $dir rm -q -- $f }
    foreach ($r in $rename) { $from, $to = $r -split '=', 2; New-Item -ItemType Directory -Force (Split-Path (Join-Path $dir $to)) | Out-Null; & $git -C $dir mv -- $from $to }
    Invoke-Commit $dir 'head'
    $cfgFile = "$dir.json"; $outFile = "$dir.out"
    [IO.File]::WriteAllText($cfgFile, $config)
    $env:CONFIG_FILE = $cfgFile; $env:BASE_SHA = $baseSha; $env:OUTPUT_FILE = $outFile
    Push-Location $dir
    try { $out = (& bash $configScript 2>&1) -join "`n"; $code = $LASTEXITCODE }
    finally { Pop-Location }
    Remove-Item -Recurse -Force $dir, $cfgFile, $outFile -ErrorAction SilentlyContinue
    $ok = $code -eq $expected -and ($mustSay -eq '' -or $out.Contains($mustSay)) -and ($mustNotSay -eq '' -or $out -notmatch $mustNotSay)
    Assert-True $name $ok "código $code; $out"
}

# Rutas legítimas: la ortografía exacta de una ruta protegida (la cubre CODEOWNERS) y el resto del código.
Invoke-Check 'Verde: rutas protegidas con la ortografía exacta, en la raíz y anidadas' @() @('CLAUDE.md', '.claude/settings.json', 'src/app/CLAUDE.md', 'src/app/.claude/skills/x/SKILL.md', '.github/workflows/ci.yml', 'README.md') 0
Invoke-Check 'Verde: rutas ordinarias' @() @('src/b.cs', 'docs/notas.md', 'tests/x/Test.cs') 0
Invoke-Check 'Verde: una ruta anclada a la raíz no protege lo anidado (docs/readme.md)' @() @('docs/readme.md', 'src/.github/workflows/x.yml') 0
Invoke-Check 'Verde: un patrón con «/» en medio se ancla a la raíz (docs/x.md no protege src/docs/X.md)' @() @('src/docs/X.md') 0 -config ('{' + $common + ', "protected": ["docs/x.md"]}')
Invoke-Check 'Rojo: el mismo patrón sí protege su variante en la raíz (Docs/X.md)' @() @('Docs/X.md') 1 '"Docs/X.md"' -config ('{' + $common + ', "protected": ["docs/x.md"]}')
Invoke-Check 'Verde: el PR borra una variante que ya estaba en la base' @('src/claude.md') @() 0 -remove @('src/claude.md')
Invoke-Check 'Verde: dentro de una carpeta protegida exacta, el resto del nombre no importa' @() @('.claude/Skills/X/SKILL.md') 0

# Variantes de mayúsculas.
Invoke-Check 'Rojo: .Claude/settings.local.json' @() @('.Claude/settings.local.json') 1 '".Claude/settings.local.json"'
Invoke-Check 'Rojo: src/claude.md' @() @('src/claude.md') 1 '"src/claude.md"'
Invoke-Check 'Rojo: src/app/Claude.local.md' @() @('src/app/Claude.local.md') 1 '"src/app/Claude.local.md"'
Invoke-Check 'Rojo: .MCP.json en una subcarpeta' @() @('src/.MCP.json') 1 '"src/.MCP.json"'
Invoke-Check 'Rojo: .github/Workflows/ci.yml' @() @('.github/Workflows/ci.yml') 1 '".github/Workflows/ci.yml"'
Invoke-Check 'Rojo: readme.md en la raíz' @() @('readme.md') 1 '"readme.md"'
Invoke-Check 'Rojo: un renombre hacia una variante' @('src/notas.md') @() 1 '"src/CLAUDE.MD"' -rename @('src/notas.md=src/CLAUDE.MD')
Invoke-Check 'Rojo: una variante que ya estaba en la base y sigue en la cabeza' @('src/Claude.md') @('src/b.cs') 1 '"src/Claude.md"'
Invoke-Check 'Rojo: punto final que Windows ignora (CLAUDE.md.)' @() @('src/CLAUDE.md.') 1 '"src/CLAUDE.md."'
Invoke-Check 'Rojo: espacio final que Windows ignora (.claude /)' @() @('.claude /settings.json') 1 '".claude /settings.json"'
Invoke-Check 'Rojo: un carácter no ASCII en un nombre que podría ser protegido (falla cerrado)' @() @("src/claud$([char]0x0435).md") 1 'src/claud'
Invoke-Check 'Rojo: el nombre del archivo se imprime entre comillas y no como un comando de Actions' @() @('::error::x/claude.md') 1 '"::error::x/claude.md"' -mustNotSay '(?m)^::error::x/'

# Colisiones que el checkout de Windows no admite.
Invoke-Check 'Rojo: dos archivos que solo difieren en mayúsculas' @() @('docs/Guia.md', 'docs/guia.md') 1 'docs/Guia.md'
Invoke-Check 'Rojo: dos carpetas que solo difieren en mayúsculas' @() @('Docs/a.md', 'docs/b.md') 1 'Docs'

# La lista «protected» de la configuración.
Invoke-Check 'Rojo: configuración sin «protected»' @() @('src/b.cs') 1 'no es válida' -config ('{' + $common + '}')
Invoke-Check 'Rojo: «protected» vacía' @() @('src/b.cs') 1 'no es válida' -config ('{' + $common + ', "protected": []}')
Invoke-Check 'Rojo: «protected» con un comodín' @() @('src/b.cs') 1 'no es válida' -config ('{' + $common + ', "protected": ["*.md"]}')
Invoke-Check 'Rojo: «protected» con «..»' @() @('src/b.cs') 1 'no es válida' -config ('{' + $common + ', "protected": ["../x"]}')
Invoke-Check 'Rojo: «protected» con un patrón repetido' @() @('src/b.cs') 1 'no es válida' -config ('{' + $common + ', "protected": ["CLAUDE.md", "CLAUDE.md"]}')

# El árbol de este repositorio, como lo verá el check después del merge.
$cfg = Get-Content -Raw -Encoding utf8 (Join-Path $root '.github/claude-review.json') | ConvertFrom-Json
Assert-True 'La configuración de ForgeMind tiene la lista «protected»' ($null -ne $cfg.protected -and @($cfg.protected).Count -gt 0)
$env:CONFIG_FILE = Join-Path $root '.github/claude-review.json'; $env:BASE_SHA = 'HEAD'; $env:OUTPUT_FILE = [IO.Path]::GetTempFileName()
Push-Location $root
try { $out = (& bash $configScript 2>&1) -join "`n"; $code = $LASTEXITCODE } finally { Pop-Location }
Remove-Item -Force $env:OUTPUT_FILE
Assert-True 'El árbol de ForgeMind no tiene variantes ni colisiones' ($code -eq 0) $out

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
