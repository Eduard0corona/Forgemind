# Pruebas de F2 (PLAN-003): las skills /plan y /tasking existen y todo plan de docs/plans/ cumple su contrato.
# - Estructura: siete secciones de nivel 2 en orden, decisiones con alternativas y riesgos con mitigación.
# - Trazabilidad: cada criterio AC- de la spec tiene al menos una tarea, cada tarea cita criterios que existen
#   (o es habilitadora), las dependencias existen y no forman ciclos, y cada tarea tiene su issue (/tasking).
# - Las reglas de contenido viven en Test-PlanText, que recibe el texto del plan y el de la spec. Los planes inválidos
#   de tests/plans/fixtures/ prueban que cada una de las quince reglas falla en su caso, y solo en las reglas que
#   el caso declara.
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

# /tasking, paso 3: con dos planes en el mismo repositorio, «TNN · » sola es ambigua. La búsqueda trae el cuerpo
# del issue y solo se reutiliza el que enlaza a este plan en su línea «Origen:».
$taskingText = Get-Content -Raw -Encoding utf8 (Join-Path $root '.claude/skills/tasking/SKILL.md')
$step3 = [regex]::Match($taskingText, '(?ms)^3\. \*\*No duplicar\.\*\*.*?(?=^4\. )').Value
Assert-True '/tasking, paso 3: la búsqueda trae la línea «Origen:» del cuerpo' (
    $step3 -match 'gh api "repos/OWNER/REPO/issues\?state=all[^\n]*\.body[^\n]*startswith\("Origen:"\)')
Assert-True '/tasking, paso 3: reutiliza solo si el título empieza con «TNN · » y «Origen:» enlaza al archivo del plan y nombra la tarea' (
    $step3 -match 'Reutiliza el número solo si el título empieza con `TNN · ` \*\*y\*\* la línea `Origen:` enlaza a este plan \(contiene `docs/plans/PLAN-NNN-tema\.md`[^)]*\) y nombra la tarea `TNN`')
Assert-True '/tasking, paso 3: con el mismo título y otro plan en «Origen:», el issue es ajeno' (
    $step3 -match 'Un issue con el mismo título y otro plan en `Origen:` es ajeno')
Assert-True '/tasking, paso 3: con más de un candidato se detiene y avisa al propietario' (
    $step3 -match 'Si más de un issue cumple todo eso, no elijas: detente y avísale al propietario')

# Los planes
$plans = @(Get-ChildItem (Join-Path $root 'docs/plans') -Filter '*.md' -File -Recurse -ErrorAction SilentlyContinue)
Assert-True 'Hay al menos un plan en docs/plans' ($plans.Count -gt 0)
$numbers = @(Get-ChildItem (Join-Path $root 'docs') -Filter '*.md' -File -Recurse |
    Where-Object { $_.Name -match '^PLAN-(\d{3})' } | ForEach-Object { $Matches[1] })
$repeated = @($numbers | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name)
Assert-True 'Ningún número PLAN-NNN se repite en docs' ($repeated.Count -eq 0) ($repeated -join ', ')

$titles = 'Origen y alcance', 'Decisiones', 'Arquitectura', 'Riesgos', 'Tareas', 'Trazabilidad', 'Revisión crítica'

function Test-PlanText([string] $PlanText, [string] $SpecText) {
    # Valida el texto de un plan contra el texto de su spec, sin tocar el disco ni la red.
    # Devuelve una comprobación por regla: Clave (estable, para los fixtures), Nombre, Ok y Detalle.
    $results = [System.Collections.Generic.List[object]]::new()
    function Add-Check([string] $clave, [string] $nombre, [bool] $ok, [string] $detalle = '') {
        $results.Add([pscustomobject]@{ Clave = $clave; Nombre = $nombre; Ok = $ok; Detalle = $detalle })
    }
    $text = $PlanText

    $found = @([regex]::Matches($text, '(?m)^## (.+?)[ \t]*\r?$') | ForEach-Object { $_.Groups[1].Value })
    Add-Check 'secciones' 'tiene las siete secciones en orden' (($found -join '|') -ceq ($titles -join '|')) ($found -join ' / ')
    $empty = @($titles | Where-Object { (Get-Section $text $_).Trim().Length -eq 0 })
    Add-Check 'secciones-vacias' 'no tiene secciones vacías' ($empty.Count -eq 0) ($empty -join ', ')

    $repo = [regex]::Match((Get-Section $text 'Origen y alcance'), '(?m)^Repositorio: (?<r>[\w.-]+/[\w.-]+)[ \t]*\r?$').Groups['r'].Value
    Add-Check 'repositorio' 'nombra su repositorio con «Repositorio: owner/repo»' ($repo.Length -gt 0)
    $specAc = @([regex]::Matches($SpecText, '(?m)^- (AC-\d{3}) ') | ForEach-Object { $_.Groups[1].Value })

    # Decisiones y riesgos
    $decisions = @([regex]::Matches((Get-Section $text 'Decisiones'), '(?ms)^### (D\d{2}) [^\n]*\n(?:(?!^### ).)*?^Alternativas: [^\n]*\S'))
    Add-Check 'decisiones' 'tiene decisiones D01… con su línea «Alternativas:»' ($decisions.Count -gt 0 -and
        $decisions.Count -eq ([regex]::Matches((Get-Section $text 'Decisiones'), '(?m)^### ').Count))
    $risks = @(Get-TableRows (Get-Section $text 'Riesgos'))
    Add-Check 'riesgos' 'tiene riesgos R01… con mitigación' ($risks.Count -gt 0 -and
        @($risks | Where-Object { $_.Count -lt 3 -or $_[0] -notmatch '^R\d{2}$' -or $_[2].Length -eq 0 }).Count -eq 0)

    # Tareas: | ID | Título | Criterios | Depende de | Terminada cuando | Issue |
    # Las filas que no tienen seis celdas fallan aquí y se descartan para las reglas siguientes.
    $rows = @(Get-TableRows (Get-Section $text 'Tareas'))
    $tasks = @($rows | Where-Object { $_.Count -eq 6 })
    $ids = @($tasks | ForEach-Object { $_[0] })
    Add-Check 'tareas' 'tiene tareas T01… con seis columnas' ($rows.Count -gt 0 -and $tasks.Count -eq $rows.Count -and
        @($tasks | Where-Object { $_[0] -notmatch '^T\d{2}$' -or $_[1].Length -eq 0 -or $_[4].Length -eq 0 }).Count -eq 0)
    Add-Check 'tareas-unicas' 'no repite identificadores de tarea' ($ids.Count -eq @($ids | Select-Object -Unique).Count)

    # Formato de las celdas: un error de escritura como «T7» o «AC-07» no se puede ignorar en silencio.
    $badCells = @($tasks | Where-Object {
        $_[2] -cnotmatch '^(Habilitadora|AC-\d{3}(, AC-\d{3})*)$' -or $_[3] -cnotmatch '^(—|T\d{2}(, T\d{2})*)$'
    } | ForEach-Object { $_[0] })
    Add-Check 'formato-celdas' '«Criterios» y «Depende de» tienen el formato del contrato' ($badCells.Count -eq 0) ($badCells -join ', ')

    $taskAc = @{}
    $badAc = @()
    foreach ($t in $tasks) {
        $cited = @([regex]::Matches($t[2], 'AC-\d{3}') | ForEach-Object { $_.Value })
        $taskAc[$t[0]] = $cited
        if ($t[2] -ne 'Habilitadora' -and $cited.Count -eq 0) { $badAc += "$($t[0]) sin criterios" }
        $badAc += @($cited | Where-Object { $_ -notin $specAc } | ForEach-Object { "$($t[0]) cita $_, que no está en la spec" })
    }
    Add-Check 'criterios' 'cada tarea cita criterios de la spec o es «Habilitadora»' ($badAc.Count -eq 0) ($badAc -join ' / ')

    # Dependencias: existen y no forman ciclos (DFS de tres colores).
    $deps = @{}
    foreach ($t in $tasks) { $deps[$t[0]] = @([regex]::Matches($t[3], 'T\d{2}') | ForEach-Object { $_.Value }) }
    $missing = @($deps.Keys | ForEach-Object { $k = $_; $deps[$k] | Where-Object { $_ -notin $ids } | ForEach-Object { "$k → $_" } })
    Add-Check 'dependencias-existen' 'las dependencias son tareas del plan' ($missing.Count -eq 0) ($missing -join ' / ')
    $state = @{}
    $cycle = [ref] $false
    function Visit([string] $n) {
        if ($state[$n] -eq 1) { $cycle.Value = $true; return }
        if ($state[$n] -eq 2) { return }
        $state[$n] = 1
        foreach ($d in @($deps[$n])) { if ($d -in $ids) { Visit $d } }
        $state[$n] = 2
    }
    foreach ($n in $ids) { Visit $n }
    Add-Check 'dependencias-ciclos' 'las dependencias no forman ciclos' (-not $cycle.Value)

    # Issues (/tasking): un issue distinto por tarea, del repositorio del plan, con el mismo número en el texto y en el enlace.
    $issues = @()
    $badIssues = @()
    foreach ($t in $tasks) {
        $m = [regex]::Match($t[5], '^\[#(?<n>\d+)\]\(https://github\.com/(?<r>[\w.-]+/[\w.-]+)/issues/(?<m>\d+)\)$')
        if (-not $m.Success -or $m.Groups['n'].Value -ne $m.Groups['m'].Value -or $m.Groups['r'].Value -ne $repo) { $badIssues += $t[0] }
        else { $issues += ($m.Groups['r'].Value + '#' + $m.Groups['m'].Value).ToLowerInvariant() }
    }
    Add-Check 'issues-formato' 'cada tarea tiene su issue «[#N](https://github.com/<Repositorio>/issues/N)»' ($badIssues.Count -eq 0) ($badIssues -join ', ')
    Add-Check 'issues-unicos' 'no repite issues' ($issues.Count -eq @($issues | Sort-Object -Unique).Count)

    # Trazabilidad: | Criterio | Tareas |, una fila por criterio de la spec, coherente con la tabla de tareas.
    $trace = @(Get-TableRows (Get-Section $text 'Trazabilidad'))
    $traceAc = @($trace | ForEach-Object { $_[0] })
    $uncovered = @($specAc | Where-Object { $_ -notin $traceAc })
    Add-Check 'trazabilidad-cobertura' 'la trazabilidad cubre todos los criterios de la spec' ($specAc.Count -gt 0 -and $uncovered.Count -eq 0) ($uncovered -join ', ')
    $incoherent = @()
    foreach ($row in $trace) {
        $listed = @([regex]::Matches($row[1], 'T\d{2}') | ForEach-Object { $_.Value })
        $expected = @($ids | Where-Object { $row[0] -in $taskAc[$_] })
        if ($listed.Count -eq 0 -or (($listed | Sort-Object) -join ',') -ne (($expected | Sort-Object) -join ',')) {
            $incoherent += "$($row[0]): $($listed -join ',') ≠ $($expected -join ',')"
        }
    }
    Add-Check 'trazabilidad-coherente' 'la trazabilidad coincide con la tabla de tareas' ($incoherent.Count -eq 0) ($incoherent -join ' / ')

    $results
}

foreach ($plan in $plans) {
    $name = $plan.Name
    $text = Get-Content -Raw -Encoding utf8 $plan.FullName
    Assert-True "$name tiene nombre PLAN-NNN-tema.md y está en docs/plans" ($name -cmatch '^PLAN-\d{3}-[A-Za-z0-9-]+\.md$' -and $plan.Directory.Name -ceq 'plans')

    # La spec de origen: la ruta y su existencia se comprueban aquí; su contenido, en Test-PlanText.
    $specRel = [regex]::Match((Get-Section $text 'Origen y alcance'), '(?m)^Spec: `(?<p>docs/specs/SPEC-\d{3}-[A-Za-z0-9-]+\.md)`').Groups['p'].Value
    $specPath = if ($specRel) { Join-Path $root $specRel } else { '' }
    $specFound = [bool] ($specRel -and (Test-Path $specPath))
    Assert-True "$name nombra su spec con «Spec: `docs/specs/…`» y la spec existe" $specFound $specRel
    $specText = if ($specFound) { Get-Content -Raw -Encoding utf8 $specPath } else { '' }

    foreach ($check in Test-PlanText -PlanText $text -SpecText $specText) {
        Assert-True "${name}: $($check.Nombre)" $check.Ok $check.Detalle
    }
}

# Planes inválidos de ejemplo: cada fixture es una copia de valido.md con un solo cambio, y tiene que fallar
# exactamente en las reglas de su caso (y en ninguna otra, para que el caso no pase por un error ajeno). Dos casos
# fallan en dos reglas porque el cambio arrastra a la segunda: sin «Repositorio:» ningún enlace de issue es del
# repositorio del plan, y una tarea repetida deja la trazabilidad con los criterios de la última fila.
# Cada regla de Test-PlanText tiene al menos un fixture que la hace fallar; lo comprueba el caso siguiente.
$fixtures = Join-Path $PSScriptRoot 'fixtures'
$fixtureSpec = Get-Content -Raw -Encoding utf8 (Join-Path $fixtures 'spec.md')
$fixtureCases = [ordered]@{
    'valido.md'                  = ''
    'ciclo.md'                   = 'dependencias-ciclos'
    'dependencia-inexistente.md' = 'dependencias-existen'
    'criterio-fuera-de-spec.md'  = 'criterios'
    'celda-t7.md'                = 'formato-celdas'
    'trazabilidad-incompleta.md' = 'trazabilidad-cobertura'
    'issue-repetido.md'          = 'issues-unicos'
    'numero-distinto.md'         = 'issues-formato'
    'repositorio-ajeno.md'       = 'issues-formato'
    'secciones-en-desorden.md'   = 'secciones'
    'seccion-vacia.md'           = 'secciones-vacias'
    'sin-repositorio.md'         = 'repositorio,issues-formato'
    'decision-sin-alternativas.md' = 'decisiones'
    'riesgo-sin-mitigacion.md'   = 'riesgos'
    'fila-cinco-celdas.md'       = 'tareas'
    'tarea-repetida.md'          = 'tareas-unicas,trazabilidad-coherente'
    'trazabilidad-incoherente.md' = 'trazabilidad-coherente'
}
$orphans = @(Get-ChildItem $fixtures -Filter '*.md' -File | Where-Object { $_.Name -ne 'spec.md' -and -not $fixtureCases.Contains($_.Name) } | ForEach-Object Name)
Assert-True 'Cada fixture de tests/plans/fixtures tiene su caso esperado' ($orphans.Count -eq 0) ($orphans -join ', ')
$allKeys = @(Test-PlanText -PlanText '' -SpecText '' | ForEach-Object Clave)
$coveredKeys = @($fixtureCases.Values | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$uncoveredKeys = @($allKeys | Where-Object { $_ -notin $coveredKeys })
Assert-True 'Cada regla de Test-PlanText tiene un fixture que la hace fallar' ($uncoveredKeys.Count -eq 0) ($uncoveredKeys -join ', ')
foreach ($case in $fixtureCases.GetEnumerator()) {
    $fixtureText = Get-Content -Raw -Encoding utf8 (Join-Path $fixtures $case.Key)
    $failed = @(Test-PlanText -PlanText $fixtureText -SpecText $fixtureSpec | Where-Object { -not $_.Ok } | ForEach-Object Clave)
    $label = if ($case.Value) { "falla solo en «$($case.Value)»" } else { 'pasa todas las comprobaciones' }
    Assert-True "Fixture $($case.Key) $label" (($failed -join ',') -ceq $case.Value) "falló en: $($failed -join ', ')"
}

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
