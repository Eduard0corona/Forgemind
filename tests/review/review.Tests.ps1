# Pruebas de la revisión automática por proyecto (PLAN-003 §6, cambios 2, 3 y 4; F3).
# - La configuración del proyecto (.github/claude-review.json) tiene áreas válidas y documentos de reglas que existen.
# - El veredicto (.github/scripts/claude-review-summary.sh) pone el check en rojo con BLOCKER, con MAJOR, con la
#   revisión incompleta, con un área que no corrió o con un resultado que falta; y en verde solo con una revisión
#   completa sin BLOCKER ni MAJOR.
# - El workflow lee la configuración y el script desde la rama base, no desde la cabeza del PR.
# Uso, desde la raíz del repositorio: pwsh -NoProfile -File tests/review/review.Tests.ps1
# Requiere bash y jq. Sale con 1 si algún caso falla.
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '../..')
$script:count = 0
$script:failures = 0

function Assert-True([string] $name, [bool] $condition, [string] $detail = '') {
    $script:count++
    if ($condition) { Write-Host "ok   $name" }
    else { $script:failures++; Write-Host "FAIL $name $detail" }
}

# La configuración
$configPath = Join-Path $root '.github/claude-review.json'
$config = $null
try { $config = Get-Content -Raw -Encoding utf8 $configPath | ConvertFrom-Json } catch { }
Assert-True 'La configuración de la revisión existe y es JSON' ($null -ne $config)
if ($config) {
    foreach ($field in 'project', 'rules', 'hunt', 'report', 'blocker') {
        Assert-True "La configuración tiene «$field»" ([string]$config.$field -match '\S')
    }
    $areas = @($config.areas)
    Assert-True 'La configuración tiene al menos un área' ($areas.Count -gt 0)
    $bad = @($areas | Where-Object { $_.area -cnotmatch '^[a-z0-9-]+$' -or -not ($_.title -match '\S') -or -not ($_.paths -match '\S') -or -not ($_.focus -match '\S') })
    Assert-True 'Cada área tiene id en minúsculas, título, rutas y foco' ($bad.Count -eq 0) (($bad | ForEach-Object area) -join ', ')
    $ids = @($areas | ForEach-Object area)
    Assert-True 'Los ids de área no se repiten' ($ids.Count -eq @($ids | Select-Object -Unique).Count)
    $docs = @([regex]::Matches([string]$config.rules, '(?<![\w/.-])((?:docs/|\.github/)?[\w./-]+\.md)\b') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
    $missingDocs = @($docs | Where-Object { -not (Test-Path (Join-Path $root $_)) })
    Assert-True 'Los documentos de reglas citados existen' ($docs.Count -gt 0 -and $missingDocs.Count -eq 0) ($missingDocs -join ', ')
}

# El veredicto, con resultados de área simulados.
$summary = Join-Path $root '.github/scripts/claude-review-summary.sh'
Assert-True 'El script del veredicto existe' (Test-Path $summary)

function Invoke-Summary([string] $name, [hashtable[]] $results, [string] $areas, [int] $expected, [string] $mustSay = '') {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('review-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $dir | Out-Null
    foreach ($r in $results) { ($r | ConvertTo-Json -Compress) | Set-Content -Encoding utf8 (Join-Path $dir "$($r.area).json") }
    $env:RESULTS_DIR = $dir; $env:REVIEW_AREAS = $areas; $env:HEAD_SHA = 'abc1234'; $env:BODY_FILE = Join-Path $dir 'body.md'
    $out = if (Test-Path $summary) { (& bash $summary 2>&1) -join "`n" } else { 'sin script' }
    $code = if (Test-Path $summary) { $LASTEXITCODE } else { -1 }
    $body = if (Test-Path $env:BODY_FILE) { Get-Content -Raw $env:BODY_FILE } else { '' }
    Remove-Item -Recurse -Force $dir
    Assert-True $name ($code -eq $expected -and ($mustSay -eq '' -or $body -match [regex]::Escape($mustSay))) "código $code; $out"
}

$clean = @{ area = 'a'; title = 'A'; status = 'reviewed'; blocker = 0; major = 0; minor = 2; incomplete = $false; skipped = @(); summary = 'MINOR x' }
Invoke-Summary 'Verde: revisión completa sin BLOCKER ni MAJOR' @($clean, @{ area = 'b'; title = 'B'; status = 'empty' }) 'a b' 0 'Commit evaluado: `abc1234`'
Invoke-Summary 'Rojo: un BLOCKER' @(($clean.Clone() + @{}) | ForEach-Object { $_.blocker = 1; $_ }) 'a' 1 '**BLOCKER** 1'
Invoke-Summary 'Rojo: un MAJOR (cambio 3)' @(($clean.Clone()) | ForEach-Object { $_.major = 1; $_ }) 'a' 1 '**MAJOR** 1'
Invoke-Summary 'Rojo: revisión incompleta' @(($clean.Clone()) | ForEach-Object { $_.incomplete = $true; $_ }) 'a' 1 'Revisión incompleta'
Invoke-Summary 'Rojo: archivos sin revisar aunque incomplete diga false' @(($clean.Clone()) | ForEach-Object { $_.skipped = @('x.cs'); $_ }) 'a' 1 'x.cs'
Invoke-Summary 'Rojo: un área que no corrió (cambio 3)' @($clean, @{ area = 'b'; title = 'B'; status = 'not-run' }) 'a b' 1 'Claude no corrió en'
Invoke-Summary 'Rojo: el resultado de un área no llegó' @($clean) 'a b' 1 'su revisión falló'
Invoke-Summary 'Verde: un PR sin cambios que revisar' @(@{ area = 'a'; title = 'A'; status = 'empty' }) 'a' 0 'no tiene cambios'

# El workflow
$wf = Get-Content -Raw -Encoding utf8 (Join-Path $root '.github/workflows/claude-code-review.yml')
Assert-True 'El workflow lee la configuración desde la rama base' ($wf -match 'git show "origin/\$BASE_REF:\.github/claude-review\.json"')
Assert-True 'El workflow lee el script del veredicto desde la rama base' ($wf -match 'git show "origin/\$BASE_REF:\.github/scripts/claude-review-summary\.sh"')
Assert-True 'La matriz de áreas sale de la configuración' ($wf -match 'fromJSON\(needs\.config\.outputs\.areas\)')
Assert-True 'El prompt no tiene texto propio de ForgeMind' ($wf -notmatch 'SPEC-001|PLAN-001|ForgeMind is a')
Assert-True 'Dependabot y forks terminan en rojo, no omitidos (cambio 4)' ($wf -match 'Sin revisión posible')

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
