# Pruebas de F2 (PLAN-003): las skills /plan y /tasking existen y todo plan de docs/plans/ cumple su contrato.
# - Estructura: siete secciones de nivel 2 en orden, decisiones con alternativas y riesgos con mitigación.
# - Trazabilidad: cada criterio AC- de la spec tiene al menos una tarea, cada tarea cita criterios que existen
#   (o es habilitadora), las dependencias existen y no forman ciclos, y cada tarea tiene su issue (/tasking).
# Uso, desde la raíz del repositorio: pwsh -NoProfile -File tests/plans/plans.Tests.ps1
# No usa red: los issues se comprueban por su enlace en el plan. Sale con 1 si algún caso falla.
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '../..')
$script:count = 0
$script:failures = 0

function Assert-True([string] $name, [bool] $condition, [string] $detail = '') {
    $script:count++
    if ($condition) { Write-Host "ok   $name" }
    else { $script:failures++; Write-Host "FAIL $name $detail" }
}

function Get-Section([string] $text, [string] $title) {
    [regex]::Match($text, '(?ms)^## ' + [regex]::Escape($title) + '[ \t]*\r?$(.*?)(?=^## |\z)').Groups[1].Value
}

function Get-TableRows([string] $section) {
    # Filas de una tabla Markdown, sin el encabezado ni la línea de separación.
    $rows = @([regex]::Matches($section, '(?m)^\|.*\|[ \t]*\r?$') | ForEach-Object { $_.Value.Trim() })
    if ($rows.Count -lt 2) { return @() }
    @($rows | Select-Object -Skip 2 | ForEach-Object { , @(($_.Trim('|') -split '\|') | ForEach-Object { $_.Trim() }) })
}

# Las skills
foreach ($skillName in 'plan', 'tasking', 'implementar') {
    $skill = Join-Path $root ".claude/skills/$skillName/SKILL.md"
    $text = if (Test-Path $skill) { Get-Content -Raw -Encoding utf8 $skill } else { '' }
    $front = [regex]::Match($text, '\A---\r?\n(?<f>(?:.*\r?\n)*?)---\r?\n').Groups['f'].Value
    Assert-True "La skill /$skillName existe y se llama $skillName" ($front -match "(?m)^name:[ \t]*$skillName[ \t]*\r?$")
    Assert-True "La skill /$skillName tiene descripción" ($front -match '(?m)^description:[ \t]*\S')
}

# Los planes
$plans = @(Get-ChildItem (Join-Path $root 'docs/plans') -Filter '*.md' -File -Recurse -ErrorAction SilentlyContinue)
Assert-True 'Hay al menos un plan en docs/plans' ($plans.Count -gt 0)
$numbers = @(Get-ChildItem (Join-Path $root 'docs') -Filter '*.md' -File -Recurse |
    Where-Object { $_.Name -match '^PLAN-(\d{3})' } | ForEach-Object { $Matches[1] })
$repeated = @($numbers | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name)
Assert-True 'Ningún número PLAN-NNN se repite en docs' ($repeated.Count -eq 0) ($repeated -join ', ')

$titles = 'Origen y alcance', 'Decisiones', 'Arquitectura', 'Riesgos', 'Tareas', 'Trazabilidad', 'Revisión crítica'
foreach ($plan in $plans) {
    $name = $plan.Name
    $text = Get-Content -Raw -Encoding utf8 $plan.FullName
    Assert-True "$name tiene nombre PLAN-NNN-tema.md y está en docs/plans" ($name -cmatch '^PLAN-\d{3}-[A-Za-z0-9-]+\.md$' -and $plan.Directory.Name -ceq 'plans')

    $found = @([regex]::Matches($text, '(?m)^## (.+?)[ \t]*\r?$') | ForEach-Object { $_.Groups[1].Value })
    Assert-True "$name tiene las siete secciones en orden" (($found -join '|') -ceq ($titles -join '|')) ($found -join ' / ')
    $empty = @($titles | Where-Object { (Get-Section $text $_).Trim().Length -eq 0 })
    Assert-True "$name no tiene secciones vacías" ($empty.Count -eq 0) ($empty -join ', ')

    # La spec de origen
    $specRel = [regex]::Match((Get-Section $text 'Origen y alcance'), '(?m)^Spec: `(?<p>docs/specs/SPEC-\d{3}-[A-Za-z0-9-]+\.md)`').Groups['p'].Value
    $specPath = if ($specRel) { Join-Path $root $specRel } else { '' }
    Assert-True "$name nombra su spec con «Spec: `docs/specs/…`» y la spec existe" ($specRel -and (Test-Path $specPath)) $specRel
    $repo = [regex]::Match((Get-Section $text 'Origen y alcance'), '(?m)^Repositorio: (?<r>[\w.-]+/[\w.-]+)[ \t]*\r?$').Groups['r'].Value
    Assert-True "$name nombra su repositorio con «Repositorio: owner/repo»" ($repo.Length -gt 0)
    $specAc = if ($specRel -and (Test-Path $specPath)) {
        @([regex]::Matches((Get-Content -Raw -Encoding utf8 $specPath), '(?m)^- (AC-\d{3}) ') | ForEach-Object { $_.Groups[1].Value })
    } else { @() }

    # Decisiones y riesgos
    $decisions = @([regex]::Matches((Get-Section $text 'Decisiones'), '(?ms)^### (D\d{2}) [^\n]*\n(?:(?!^### ).)*?^Alternativas: [^\n]*\S'))
    Assert-True "$name tiene decisiones D01… con su línea «Alternativas:»" ($decisions.Count -gt 0 -and
        $decisions.Count -eq ([regex]::Matches((Get-Section $text 'Decisiones'), '(?m)^### ').Count))
    $risks = @(Get-TableRows (Get-Section $text 'Riesgos'))
    Assert-True "$name tiene riesgos R01… con mitigación" ($risks.Count -gt 0 -and
        @($risks | Where-Object { $_.Count -lt 3 -or $_[0] -notmatch '^R\d{2}$' -or $_[2].Length -eq 0 }).Count -eq 0)

    # Tareas: | ID | Título | Criterios | Depende de | Terminada cuando | Issue |
    $tasks = @(Get-TableRows (Get-Section $text 'Tareas'))
    $ids = @($tasks | ForEach-Object { $_[0] })
    Assert-True "$name tiene tareas T01… con seis columnas" ($tasks.Count -gt 0 -and
        @($tasks | Where-Object { $_.Count -ne 6 -or $_[0] -notmatch '^T\d{2}$' -or $_[1].Length -eq 0 -or $_[4].Length -eq 0 }).Count -eq 0)
    Assert-True "$name no repite identificadores de tarea" ($ids.Count -eq @($ids | Select-Object -Unique).Count)

    # Formato de las celdas: un error de escritura como «T7» o «AC-07» no se puede ignorar en silencio.
    $badCells = @($tasks | Where-Object {
        $_[2] -cnotmatch '^(Habilitadora|AC-\d{3}(, AC-\d{3})*)$' -or $_[3] -cnotmatch '^(—|T\d{2}(, T\d{2})*)$'
    } | ForEach-Object { $_[0] })
    Assert-True "${name}: «Criterios» y «Depende de» tienen el formato del contrato" ($badCells.Count -eq 0) ($badCells -join ', ')

    $taskAc = @{}
    $badAc = @()
    foreach ($t in $tasks) {
        $cited = @([regex]::Matches($t[2], 'AC-\d{3}') | ForEach-Object { $_.Value })
        $taskAc[$t[0]] = $cited
        if ($t[2] -ne 'Habilitadora' -and $cited.Count -eq 0) { $badAc += "$($t[0]) sin criterios" }
        $badAc += @($cited | Where-Object { $_ -notin $specAc } | ForEach-Object { "$($t[0]) cita $_, que no está en la spec" })
    }
    Assert-True "${name}: cada tarea cita criterios de la spec o es «Habilitadora»" ($badAc.Count -eq 0) ($badAc -join ' / ')

    # Dependencias: existen y no forman ciclos.
    $deps = @{}
    foreach ($t in $tasks) { $deps[$t[0]] = @([regex]::Matches($t[3], 'T\d{2}') | ForEach-Object { $_.Value }) }
    $missing = @($deps.Keys | ForEach-Object { $k = $_; $deps[$k] | Where-Object { $_ -notin $ids } | ForEach-Object { "$k → $_" } })
    Assert-True "${name}: las dependencias son tareas del plan" ($missing.Count -eq 0) ($missing -join ' / ')
    $state = @{}
    $script:cycle = $false
    function Visit([string] $n) {
        if ($state[$n] -eq 1) { $script:cycle = $true; return }
        if ($state[$n] -eq 2) { return }
        $state[$n] = 1
        foreach ($d in @($deps[$n])) { if ($d -in $ids) { Visit $d } }
        $state[$n] = 2
    }
    foreach ($n in $ids) { Visit $n }
    Assert-True "${name}: las dependencias no forman ciclos" (-not $script:cycle)

    # Issues (/tasking): un issue distinto por tarea, del repositorio del plan, con el mismo número en el texto y en el enlace.
    $issues = @()
    $badIssues = @()
    foreach ($t in $tasks) {
        $m = [regex]::Match($t[5], '^\[#(?<n>\d+)\]\(https://github\.com/(?<r>[\w.-]+/[\w.-]+)/issues/(?<m>\d+)\)$')
        if (-not $m.Success -or $m.Groups['n'].Value -ne $m.Groups['m'].Value -or $m.Groups['r'].Value -ne $repo) { $badIssues += $t[0] }
        else { $issues += ($m.Groups['r'].Value + '#' + $m.Groups['m'].Value).ToLowerInvariant() }
    }
    Assert-True "${name}: cada tarea tiene su issue «[#N](https://github.com/<Repositorio>/issues/N)»" ($badIssues.Count -eq 0) ($badIssues -join ', ')
    Assert-True "$name no repite issues" ($issues.Count -eq @($issues | Sort-Object -Unique).Count)

    # Trazabilidad: | Criterio | Tareas |, una fila por criterio de la spec, coherente con la tabla de tareas.
    $trace = @(Get-TableRows (Get-Section $text 'Trazabilidad'))
    $traceAc = @($trace | ForEach-Object { $_[0] })
    $uncovered = @($specAc | Where-Object { $_ -notin $traceAc })
    Assert-True "${name}: la trazabilidad cubre todos los criterios de la spec" ($specAc.Count -gt 0 -and $uncovered.Count -eq 0) ($uncovered -join ', ')
    $incoherent = @()
    foreach ($row in $trace) {
        $listed = @([regex]::Matches($row[1], 'T\d{2}') | ForEach-Object { $_.Value })
        $expected = @($ids | Where-Object { $row[0] -in $taskAc[$_] })
        if ($listed.Count -eq 0 -or (($listed | Sort-Object) -join ',') -ne (($expected | Sort-Object) -join ',')) {
            $incoherent += "$($row[0]): $($listed -join ',') ≠ $($expected -join ',')"
        }
    }
    Assert-True "${name}: la trazabilidad coincide con la tabla de tareas" ($incoherent.Count -eq 0) ($incoherent -join ' / ')
}

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
