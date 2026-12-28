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
$front = [regex]::Match($skillText, '\A---\r?\n(?<f>(?:.*\r?\n)*?)---\r?\n').Groups['f'].Value
Assert-True 'La skill se llama discovery' ($front -match '(?m)^name:[ \t]*discovery[ \t]*\r?$')
Assert-True 'La skill tiene descripción' ($front -match '(?m)^description:[ \t]*\S')
# La regla del número SPEC-NNN lee los PRs abiertos y sus archivos; sin paginar, gh api solo ve los primeros 30 elementos.
$pullCalls = @([regex]::Matches($skillText, 'gh api [^`]*pulls[^`]*') | ForEach-Object Value)
$unpaged = @($pullCalls | Where-Object { $_ -notmatch 'per_page=100&page=N' })
Assert-True 'La skill pagina los dos gh api de la regla del número' ($pullCalls.Count -ge 2 -and $unpaged.Count -eq 0) ($unpaged -join ' / ')

# PLAN-003 §7: los permisos de discovery incluyen la lectura de PRs abiertos que exige la regla del número.
$plan = Get-Content -Raw -Encoding utf8 (Join-Path $root 'docs/PLAN-003-Fabrica-con-agentes.md')
$permisos = [regex]::Match($plan, '(?m)^- \*\*Permisos por fase\.\*\*.*$').Value
Assert-True 'PLAN-003 §7 permite a discovery leer PRs abiertos con gh api, solo GET' ($permisos -match 'PRs abiertos' -and $permisos -match '`gh api`' -and $permisos -match '\bGET\b')

# Las specs
# Todos los .md de docs/specs, en cualquier subcarpeta y con cualquier capitalización: el caso del nombre rechaza los mal nombrados.
$specs = @(Get-ChildItem (Join-Path $root 'docs/specs') -Filter '*.md' -File -Recurse -ErrorAction SilentlyContinue)
Assert-True 'Hay al menos una spec en docs/specs' ($specs.Count -gt 0)
# Cada número SPEC-NNN es único entre docs/ y docs/specs/ del árbol probado. Detecta el duplicado cuando el segundo PR
# se pone al día con main. Que dos PRs en paralelo no se fusionen con el mismo número depende de los checks estrictos
# o de la merge queue de PLAN-003 §5, condición 1, que se configuran en F3.
$numbers = @(Get-ChildItem (Join-Path $root 'docs') -Filter '*.md' -File -Recurse |
    Where-Object { $_.Name -match '^SPEC-(\d{3})' } | ForEach-Object { $Matches[1] })
$repeated = @($numbers | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name)
Assert-True 'Ningún número SPEC-NNN se repite en docs' ($repeated.Count -eq 0) ($repeated -join ', ')
foreach ($spec in $specs) {
    $name = $spec.Name
    Assert-True "$name tiene nombre SPEC-NNN-tema.md y está en docs/specs" ($name -cmatch '^SPEC-\d{3}-[A-Za-z0-9-]+\.md$' -and $spec.Directory.Name -ceq 'specs')
    $out = (& dotnet run (Join-Path $root 'docs/evidence/B00/validar.cs') -- $spec.FullName 2>&1) -join "`n"
    Assert-True "$name pasa validar.cs" ($LASTEXITCODE -eq 0 -and $out -match "$([regex]::Escape($name))\s+OK") $out

    $text = Get-Content -Raw -Encoding utf8 $spec.FullName
    $open = [regex]::Match($text, '(?ms)^## Preguntas abiertas\s*$(.*?)(?=^## )').Groups[1].Value
    $answered = [regex]::Match($open, '(?ms)^### Respondidas\s*$(.*?)(?=^### |\z)').Groups[1].Value
    # Cada viñeta de «Respondidas» es «- P01 Pregunta → Respuesta (27 de diciembre de 2026)», con respuesta no vacía.
    # Cualquier elemento de lista (-, *, +, 1. o 1), con o sin sangría) cuenta como pregunta y tiene que cumplir el formato.
    $bullets = @([regex]::Matches($answered, '(?m)^[ \t]*(?:[-*+]|\d+[.)])[ \t].*$') | ForEach-Object { $_.Value.TrimEnd() })
    $entry = '^- P(?<id>\d{2}) \S.*? → (?<answer>.*?\S)\s*\((?<date>\d{1,2} de [a-záéíóú]+ de \d{4})\)$'
    $entries = @($bullets | Where-Object { $_ -match $entry -and $Matches.answer -notmatch '^\(\d{1,2} de ' })
    Assert-True "$name registra preguntas respondidas por el propietario" ($entries.Count -gt 0)
    # Toda pregunta numerada (P01…) de «Preguntas abiertas» cuenta, esté o no en «Respondidas».
    $item = '(?m)^[ \t]*(?:[-*+]|\d+[.)])[ \t]+P(\d{2})\b.*$'
    $numbered = @([regex]::Matches($open, $item))
    $ids = @($numbered | ForEach-Object { $_.Groups[1].Value })
    Assert-True "$name no repite identificadores de pregunta" ($ids.Count -eq @($ids | Select-Object -Unique).Count)
    $loose = @($numbered | ForEach-Object { $_.Value.TrimEnd() } | Where-Object { $_ -notin $bullets })
    $bad = @(@($bullets | Where-Object { $_ -notin $entries }) + $loose)
    Assert-True "$name no deja preguntas sin respuesta" ($bad.Count -eq 0 -and $open -notmatch '(?m)^### Sin respuesta') ($bad -join ' / ')
}

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
