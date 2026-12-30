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

# Reglas «patrón dueño…» de un CODEOWNERS, en orden y sin comentarios.
function Get-Rules([string] $path) {
    $rules = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path $path)) { return , $rules }
    foreach ($line in Get-Content -Encoding utf8 $path) {
        $l = ($line -replace '#.*$', '').Trim()
        if (-not $l) { continue }
        $parts = $l -split '\s+'
        $rules.Add([pscustomobject]@{ Pattern = $parts[0]; Owners = @($parts | Select-Object -Skip 1) })
    }
    , $rules
}

# Si un patrón coincide con una ruta, como lo aplica GitHub para los patrones que usan estos archivos:
# «/x» y «x/y» se anclan en la raíz; «x» y «x/» coinciden en cualquier carpeta; «x/» es una carpeta y todo lo que tiene. Distingue
# mayúsculas. Un comodín no está soportado aquí y hace fallar la prueba de patrones.
function Test-Match([string] $pattern, [string] $path) {
    $anchored = $pattern.StartsWith('/') -or $pattern.TrimEnd('/').Contains('/')
    $p = $pattern.TrimStart('/')
    $dir = $p.EndsWith('/')
    $p = $p.TrimEnd('/')
    $segments = $path -split '/'
    for ($i = 0; $i -lt $segments.Count; $i++) {
        if ($anchored -and $i -gt 0) { break }
        $rest = ($segments[$i..($segments.Count - 1)]) -join '/'
        if ($dir) { if ($rest.StartsWith("$p/", [StringComparison]::Ordinal)) { return $true } }
        elseif ($rest -ceq $p -or $rest.StartsWith("$p/", [StringComparison]::Ordinal)) { return $true }
    }
    $false
}

# Los dueños de una ruta: los de la última regla que coincide (vacío si ninguna).
function Get-OwnersOf($rules, [string] $path) {
    $owners = @()
    foreach ($r in $rules) { if (Test-Match $r.Pattern $path) { $owners = $r.Owners } }
    , $owners
}

# El modelo de coincidencia, con las reglas de gitignore que usa GitHub: un patrón con una «/» al inicio o en medio
# queda anclado a la raíz; sin otra «/» que la final, coincide en cualquier carpeta.
$matchCases = @(
    @('.claude/', 'src/app/.claude/x', $true), @('.claude/', '.claude/x', $true),
    @('/.claude/', 'src/app/.claude/x', $false), @('.claude/skills/', '.claude/skills/x/SKILL.md', $true),
    @('.claude/skills/', 'src/app/.claude/skills/x/SKILL.md', $false), @('docs/x.md', 'src/docs/x.md', $false),
    @('CLAUDE.md', 'src/app/CLAUDE.md', $true), @('CLAUDE.md', 'src/app/claude.md', $false)
)
$wrong = @($matchCases | Where-Object { (Test-Match $_[0] $_[1]) -ne $_[2] } | ForEach-Object { "$($_[0]) ~ $($_[1])" })
Assert-True 'Test-Match ancla los patrones con «/» al inicio o en medio, como GitHub' ($wrong.Count -eq 0) ($wrong -join ', ')

# Rutas de ejemplo que tienen que quedar a nombre del propietario. Claude Code carga CLAUDE.md y .claude/ también de
# subcarpetas, como la guarda R4, así que se protegen en cualquier nivel.
$protectedPaths = '.github/workflows/ci.yml', '.claude/settings.json', '.claude/skills/x/SKILL.md',
    'src/app/.claude/skills/x/SKILL.md', 'CLAUDE.md', 'src/app/CLAUDE.md', 'CLAUDE.local.md', 'src/app/CLAUDE.local.md', '.githooks/pre-push', '.mcp.json',
    'src/app/.mcp.json', '.github/claude-review.json', '.github/scripts/claude-review-summary.sh',
    '.github/pull_request_template.md', '.github/CODEOWNERS'
# Y rutas que no son protegidas: el resto del código no necesita al propietario.
# Ninguna es una variante en mayúsculas de una ruta protegida: esas las rechaza un check aparte (ver el README).
$freePaths = 'src/app/Program.cs', 'tests/app/AppTests.cs', 'docs/notas.md', 'src/app/notas.md'

function Test-Codeowners([string] $label, [string] $file, [string[]] $extra) {
    $rules = Get-Rules (Join-Path $root $file)
    Assert-True "$label existe" ($rules.Count -gt 0)
    $wild = @($rules | Where-Object { $_.Pattern -match '[*?\[]' } | ForEach-Object Pattern)
    Assert-True "$label no usa comodines (ni una regla general «*»)" ($wild.Count -eq 0) ($wild -join ', ')
    $missing = @(@($protectedPaths) + @($extra) | Where-Object { (Get-OwnersOf $rules $_) -notcontains $owner })
    Assert-True "${label}: cada ruta protegida es del propietario, con la última regla que coincide" ($missing.Count -eq 0) ($missing -join ', ')
    $owned = @($freePaths | Where-Object { (Get-OwnersOf $rules $_).Count -gt 0 })
    Assert-True "$label no pide al propietario en rutas no protegidas" ($owned.Count -eq 0) ($owned -join ', ')
    $others = @($rules | Where-Object { @($_.Owners | Where-Object { $_ -ne $owner }).Count -gt 0 } | ForEach-Object Pattern)
    Assert-True "$label no nombra a nadie más que al propietario" ($others.Count -eq 0) ($others -join ', ')
}
# CODEOWNERS de ForgeMind: además, los documentos de reglas que lista .github/claude-review.json.
$config = Get-Content -Raw -Encoding utf8 (Join-Path $root '.github/claude-review.json') | ConvertFrom-Json
$docs = @([regex]::Matches([string]$config.rules, '(?<![\w/.-])((?:docs/|\.github/)?[\w./-]+\.md)\b') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
Assert-True 'La configuración de la revisión lista documentos de reglas' ($docs.Count -gt 0)
Test-Codeowners 'El CODEOWNERS de ForgeMind' '.github/CODEOWNERS' $docs
# El check de variantes de mayúsculas (claude-review-config.sh) revisa la lista «protected» de la configuración: tiene
# que tener los mismos patrones que CODEOWNERS, ni uno más ni uno menos.
$coPatterns = @((Get-Rules (Join-Path $root '.github/CODEOWNERS')) | ForEach-Object Pattern | Sort-Object -CaseSensitive)
$cfgPatterns = @(@($config.protected) | Where-Object { $null -ne $_ } | Sort-Object -CaseSensitive)
Assert-True 'La lista «protected» de la revisión tiene los mismos patrones que CODEOWNERS' ($cfgPatterns.Count -gt 0 -and (($coPatterns -join "`n") -ceq ($cfgPatterns -join "`n"))) ("solo en CODEOWNERS: " + (@($coPatterns | Where-Object { $cfgPatterns -cnotcontains $_ }) -join ', ') + "; solo en «protected»: " + (@($cfgPatterns | Where-Object { $coPatterns -cnotcontains $_ }) -join ', '))

# Plantilla de proyecto: CODEOWNERS
Test-Codeowners 'La plantilla de CODEOWNERS' 'fabrica/proyecto/CODEOWNERS' @()

# Plantilla de proyecto: ruleset de main
$rs = $null
try { $rs = Get-Content -Raw -Encoding utf8 (Join-Path $root 'fabrica/proyecto/ruleset-main.json') | ConvertFrom-Json } catch { }
Assert-True 'El ruleset existe y es JSON' ($null -ne $rs)
if ($rs) {
    Assert-True 'El ruleset aplica a la rama por omisión y está activo' ($rs.target -eq 'branch' -and $rs.enforcement -eq 'active' -and @($rs.conditions.ref_name.include) -contains '~DEFAULT_BRANCH')
    Assert-True 'El ruleset no excluye ninguna rama' ($null -ne $rs.conditions.ref_name.exclude -and @($rs.conditions.ref_name.exclude).Count -eq 0)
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
    Assert-True 'El bypass solo sirve para fusionar un PR, no para empujar, forzar ni borrar main' ($bypass.Count -eq 1 -and $bypass[0].bypass_mode -ceq 'pull_request')
}

# El README dice cómo aplicarlo y cuáles son los casos negativos (PLAN-003 §5).
$readme = if (Test-Path (Join-Path $root 'fabrica/proyecto/README.md')) { Get-Content -Raw -Encoding utf8 (Join-Path $root 'fabrica/proyecto/README.md') } else { '' }
Assert-True 'El README explica el check de variantes de mayúsculas y la lista «protected»' ($readme -cmatch '(?m)^## Variantes de mayúsculas' -and $readme -match 'claude-review-config\.sh' -and $readme -cmatch '«protected»')
# Cada caso es una fila de la tabla «Casos negativos», con el caso en la primera celda, cómo se prueba y su resultado.
$table = [regex]::Match($readme, '(?ms)^## Casos negativos\s*$(.*?)(?=^## |\z)').Groups[1].Value
foreach ($case in 'PR que toca una ruta protegida', 'PR con un hallazgo MAJOR', 'PR con un status falso', 'Push posterior a la aprobación', 'Dos PRs en paralelo', 'Push directo del propietario a main', 'Control positivo: PR normal sin aprobación', 'Variante de mayúsculas de una ruta protegida') {
    Assert-True "El README tiene la fila del caso negativo «$case»" ($table -cmatch ('(?m)^\| ' + [regex]::Escape($case) + ' \| [^|]*\S[^|]* \| [^|]*\S[^|]* \|\s*$'))
}

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
