# Pruebas del ruleset y CODEOWNERS (PLAN-003 §5, condiciones 1 a 4; F3).
# - .github/CODEOWNERS de ForgeMind asigna al propietario todas las rutas protegidas de la condición 4, incluidos los
#   documentos de reglas que lista .github/claude-review.json.
# - fabrica/proyecto/ trae la plantilla de un proyecto de la fábrica: el ruleset de main y su CODEOWNERS.
# Uso, desde la raíz del repositorio: pwsh -NoProfile -File tests/ruleset/ruleset.Tests.ps1. Sale con 1 si algún caso falla.
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '../..')
$script:count = 0
$script:failures = 0
$owner = '@Eduard0corona'

function Assert-True([string] $name, [bool] $condition, [string] $detail = '') {
    $script:count++
    if ($condition) { Write-Host "ok   $name" }
    else { $script:failures++; Write-Host "FAIL $name $detail" }
}

# Líneas «patrón dueño…» de un CODEOWNERS, sin comentarios. GitHub aplica la última regla que coincide.
function Get-Owners([string] $path) {
    $rules = @{}
    if (-not (Test-Path $path)) { return $rules }
    foreach ($line in Get-Content -Encoding utf8 $path) {
        $l = ($line -replace '#.*$', '').Trim()
        if (-not $l) { continue }
        $parts = $l -split '\s+'
        $rules[$parts[0]] = @($parts | Select-Object -Skip 1)
    }
    $rules
}

$protected = '/.github/workflows/', '/.claude/', '/.githooks/', '/CLAUDE.md', '/.mcp.json',
    '/.github/claude-review.json', '/.github/scripts/', '/.github/CODEOWNERS'

# CODEOWNERS de ForgeMind
$forge = Get-Owners (Join-Path $root '.github/CODEOWNERS')
Assert-True 'ForgeMind tiene .github/CODEOWNERS' ($forge.Count -gt 0)
$missing = @($protected | Where-Object { -not $forge.ContainsKey($_) -or $forge[$_] -notcontains $owner })
Assert-True 'Cada ruta protegida de la condición 4 es del propietario en ForgeMind' ($missing.Count -eq 0) ($missing -join ', ')
$config = Get-Content -Raw -Encoding utf8 (Join-Path $root '.github/claude-review.json') | ConvertFrom-Json
$docs = @([regex]::Matches([string]$config.rules, '(?<![\w/.-])((?:docs/|\.github/)?[\w./-]+\.md)\b') | ForEach-Object { '/' + $_.Groups[1].Value } | Select-Object -Unique)
$missingDocs = @($docs | Where-Object { -not $forge.ContainsKey($_) -or $forge[$_] -notcontains $owner })
Assert-True 'Los documentos de reglas de la revisión son del propietario en ForgeMind' ($docs.Count -gt 0 -and $missingDocs.Count -eq 0) ($missingDocs -join ', ')
$others = @($forge.Keys | Where-Object { @($forge[$_] | Where-Object { $_ -ne $owner }).Count -gt 0 })
Assert-True 'CODEOWNERS de ForgeMind no nombra a nadie más que al propietario' ($others.Count -eq 0) ($others -join ', ')
Assert-True 'CODEOWNERS de ForgeMind no tiene una regla general que cubra todo' (-not $forge.ContainsKey('*'))

# Plantilla de proyecto: CODEOWNERS
$tpl = Get-Owners (Join-Path $root 'fabrica/proyecto/CODEOWNERS')
$missingTpl = @($protected | Where-Object { -not $tpl.ContainsKey($_) -or $tpl[$_] -notcontains $owner })
Assert-True 'La plantilla de CODEOWNERS cubre todas las rutas protegidas' ($tpl.Count -gt 0 -and $missingTpl.Count -eq 0) ($missingTpl -join ', ')
Assert-True 'La plantilla de CODEOWNERS no tiene una regla general que cubra todo' (-not $tpl.ContainsKey('*'))

# Plantilla de proyecto: ruleset de main
$rs = $null
try { $rs = Get-Content -Raw -Encoding utf8 (Join-Path $root 'fabrica/proyecto/ruleset-main.json') | ConvertFrom-Json } catch { }
Assert-True 'El ruleset existe y es JSON' ($null -ne $rs)
if ($rs) {
    Assert-True 'El ruleset aplica a la rama por omisión y está activo' ($rs.target -eq 'branch' -and $rs.enforcement -eq 'active' -and @($rs.conditions.ref_name.include) -contains '~DEFAULT_BRANCH')
    $rules = @{}
    foreach ($r in @($rs.rules)) { $rules[$r.type] = $r }
    Assert-True 'Prohíbe borrar main y los push forzados' ($rules.ContainsKey('deletion') -and $rules.ContainsKey('non_fast_forward'))
    $pr = $rules['pull_request'].parameters
    Assert-True 'Exige PR con revisión de code owners (condición 4)' ($pr -and $pr.require_code_owner_review -eq $true)
    Assert-True 'Descarta aprobaciones con un push nuevo y exige aprobar el último push' ($pr.dismiss_stale_reviews_on_push -eq $true -and $pr.require_last_push_approval -eq $true)
    Assert-True 'Exige resolver las conversaciones (condición 3)' ($pr.required_review_thread_resolution -eq $true)
    Assert-True 'No exige aprobaciones generales: solo la de code owners en rutas protegidas' ($pr.required_approving_review_count -eq 0)
    Assert-True 'Solo permite squash' ((@($pr.allowed_merge_methods) -join ',') -eq 'squash')
    $sc = $rules['required_status_checks'].parameters
    Assert-True 'Los checks requeridos son estrictos: la rama al día con main (condición 1)' ($sc -and $sc.strict_required_status_checks_policy -eq $true)
    $checks = @($sc.required_status_checks)
    Assert-True 'Exige el check claude-review (condición 2)' (@($checks | ForEach-Object context) -contains 'claude-review')
    $noSource = @($checks | Where-Object { $_.integration_id -ne 15368 } | ForEach-Object context)
    Assert-True 'Cada check fija su fuente en GitHub Actions (integration_id 15368)' ($checks.Count -gt 1 -and $noSource.Count -eq 0) ($noSource -join ', ')
    $bypass = @($rs.bypass_actors)
    Assert-True 'El único bypass es el rol de administrador (el propietario), nunca una app' ($bypass.Count -eq 1 -and $bypass[0].actor_type -eq 'RepositoryRole' -and $bypass[0].actor_id -eq 5)
}

# El README dice cómo aplicarlo y cuáles son los casos negativos (PLAN-003 §5).
$readme = if (Test-Path (Join-Path $root 'fabrica/proyecto/README.md')) { Get-Content -Raw -Encoding utf8 (Join-Path $root 'fabrica/proyecto/README.md') } else { '' }
foreach ($case in 'ruta protegida', 'MAJOR', 'status falso', 'push posterior a la aprobación', 'dos PRs en paralelo') {
    Assert-True "El README describe el caso negativo «$case»" ($readme -match [regex]::Escape($case))
}

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
