# Pruebas de F1 (PLAN-003): la skill /discovery existe y toda spec de docs/specs/ cumple su contrato.
# - Estructura: validar.cs en OK (once secciones, dictamen y criterios AC-).
# - Trazabilidad: «Preguntas abiertas» registra las preguntas hechas al propietario con su respuesta.
# Uso, desde la raíz del repositorio: pwsh -NoProfile -File tests/specs/specs.Tests.ps1
# Requiere el SDK de .NET 10 en el PATH. Sale con 1 si algún caso falla.
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '../..')
$script:count = 0
$script:failures = 0

function Assert-True([string] $name, [bool] $condition, [string] $detail = '') {
    $script:count++
    if ($condition) { Write-Host "ok   $name" }
    else { $script:failures++; Write-Host "FAIL $name $detail" }
}

# La skill
$skill = Join-Path $root '.claude/skills/discovery/SKILL.md'
$skillText = if (Test-Path $skill) { Get-Content -Raw -Encoding utf8 $skill } else { '' }
Assert-True 'La skill /discovery existe' ($skillText.Length -gt 0)
Assert-True 'La skill se llama discovery' ($skillText -match '(?m)\A---\r?\n(.*\r?\n)*?name:\s*discovery\s*\r?\n')
Assert-True 'La skill tiene descripción' ($skillText -match '(?m)^description:\s*\S')

# Las specs
$specs = @(Get-ChildItem (Join-Path $root 'docs/specs') -Filter 'SPEC-*.md' -ErrorAction SilentlyContinue)
Assert-True 'Hay al menos una spec en docs/specs' ($specs.Count -gt 0)
foreach ($spec in $specs) {
    $name = $spec.Name
    Assert-True "$name tiene nombre SPEC-NNN-tema.md" ($name -cmatch '^SPEC-\d{3}-[A-Za-z0-9-]+\.md$')
    $out = (& dotnet run (Join-Path $root 'docs/evidence/B00/validar.cs') -- $spec.FullName 2>&1) -join "`n"
    Assert-True "$name pasa validar.cs" ($LASTEXITCODE -eq 0 -and $out -match "$([regex]::Escape($name))\s+OK") $out

    $text = Get-Content -Raw -Encoding utf8 $spec.FullName
    $open = [regex]::Match($text, '(?ms)^## Preguntas abiertas\s*$(.*?)(?=^## )').Groups[1].Value
    $answered = [regex]::Match($open, '(?ms)^### Respondidas\s*$(.*?)(?=^### |\z)').Groups[1].Value
    # Cada viñeta de «Respondidas» es «- P01 Pregunta → Respuesta (27 de diciembre de 2026)», con respuesta no vacía.
    $bullets = @([regex]::Matches($answered, '(?m)^- .*$') | ForEach-Object { $_.Value.TrimEnd() })
    $entry = '^- P(?<id>\d{2}) \S.*? → (?<answer>.*?\S)\s*\((?<date>\d{1,2} de [a-záéíóú]+ de \d{4})\)$'
    $entries = @($bullets | Where-Object { $_ -match $entry -and $Matches.answer -notmatch '^\(\d{1,2} de ' })
    Assert-True "$name registra preguntas respondidas por el propietario" ($entries.Count -gt 0)
    $ids = @($bullets | ForEach-Object { if ($_ -match '^- P(\d{2}) ') { $Matches[1] } })
    Assert-True "$name no repite identificadores de pregunta" ($ids.Count -eq @($ids | Select-Object -Unique).Count)
    $bad = @($bullets | Where-Object { $_ -notin $entries })
    Assert-True "$name no deja preguntas sin respuesta" ($bad.Count -eq 0 -and $open -notmatch '(?m)^### Sin respuesta') ($bad -join ' / ')
}

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
