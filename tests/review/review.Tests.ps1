# Pruebas de la revisión automática por proyecto (PLAN-003 §6, cambios 2, 3 y 4; F3).
# - La configuración del proyecto (.github/claude-review.json) tiene áreas válidas y documentos de reglas que existen.
# - El veredicto (.github/scripts/claude-review-summary.sh) pone el check en rojo con BLOCKER, con MAJOR, con la
#   revisión incompleta, con un área que no corrió o con un resultado que falta; y en verde solo con una revisión
#   completa sin BLOCKER ni MAJOR.
# - La configuración se valida y sus áreas tienen que cubrir todo el diff (.github/scripts/claude-review-config.sh).
# - El workflow lee la configuración y los scripts desde el SHA de la base del evento, no desde la cabeza del PR, y
#   un job config fallido deja el check en rojo.
# - BASE_SHA vale el SHA de la base del evento en los tres pasos que lo usan.
# - Los pasos «Read the review configuration from the base», «Build the area's diff», «Save the area's result» y
#   «Publish review summary» se extraen del YAML y se ejecutan con un GITHUB_OUTPUT, un RUNNER_TEMP y un `gh` simulados
#   (sin llamar a GitHub ni a ningún proveedor), y las condiciones `if:` del job claude-review se evalúan con escenarios
#   simulados (config fallido, borrador, fork, Dependabot, run cancelado), con el success() implícito de Actions y sin
#   aceptar && y || mezclados sin paréntesis.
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
    foreach ($r in $results) {
        $file = if ($r.ContainsKey('file')) { $r.file } else { $r.area }
        $copy = $r.Clone(); $copy.Remove('file')
        ($copy | ConvertTo-Json -Compress) | Set-Content -Encoding utf8 (Join-Path $dir "$file.json")
    }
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
Invoke-Summary 'Rojo: sin áreas ni resultados (config falló)' @() '' 1 'no hay áreas'
Invoke-Summary 'Rojo: resultado «reviewed» sin conteos' @(@{ area = 'a'; title = 'A'; status = 'reviewed' }) 'a' 1 'su revisión falló'
Invoke-Summary 'Rojo: resultado con un conteo de texto' @(($clean.Clone()) | ForEach-Object { $_.blocker = '1'; $_ }) 'a' 1 'su revisión falló'
Invoke-Summary 'Rojo: un resultado limpio de un área que no está en la configuración' @($clean, (($clean.Clone()) | ForEach-Object { $_.area = 'ajena'; $_.title = 'Ajena'; $_ })) 'a' 1 'resultado ajeno'
Invoke-Summary 'Rojo: el área del resultado no coincide con su archivo' @((($clean.Clone()) | ForEach-Object { $_.area = 'otra'; $_.file = 'a'; $_ })) 'a' 1 'su revisión falló'
Invoke-Summary 'Rojo: estado que es subcadena de uno válido («view»)' @(@{ area = 'a'; title = 'A'; status = 'view' }) 'a' 1 'su revisión falló'
Invoke-Summary 'Rojo: estado vacío' @(@{ area = 'a'; title = 'A'; status = '' }) 'a' 1 'su revisión falló'
Invoke-Summary 'Rojo: un BLOCKER con un conteo enorme' @(($clean.Clone()) | ForEach-Object { $_.blocker = [decimal]'9223372036854775808'; $_ }) 'a' 1 '**BLOCKER** 9223372036854775808'
Invoke-Summary 'Rojo: un MAJOR con un conteo enorme' @(($clean.Clone()) | ForEach-Object { $_.major = [double]1e20; $_ }) 'a' 1
Invoke-Summary 'Rojo: resultado con un estado desconocido' @(@{ area = 'a'; title = 'A'; status = 'raro' }) 'a' 1 'su revisión falló'

# La configuración: validación y cobertura del diff, en un repositorio git temporal.
$configScript = Join-Path $root '.github/scripts/claude-review-config.sh'
Assert-True 'El script de la configuración existe' (Test-Path $configScript)
$git = (Get-Command git).Source
$repoDir = Join-Path ([IO.Path]::GetTempPath()) ('review-cfg-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $repoDir | Out-Null
& $git -C $repoDir init -q -b main
New-Item -ItemType Directory (Join-Path $repoDir 'old') | Out-Null
Set-Content (Join-Path $repoDir 'old/legacy.sh') "echo uno`necho dos`necho tres"
& $git -C $repoDir add -A
& $git -C $repoDir -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q -m base
$baseSha = (& $git -C $repoDir rev-parse HEAD).Trim()
foreach ($f in 'src/a.cs', 'tests/a.cs', 'scripts/deploy.sh') {
    New-Item -ItemType Directory -Force (Split-Path (Join-Path $repoDir $f)) | Out-Null
    Set-Content (Join-Path $repoDir $f) 'x'
}
& $git -C $repoDir mv old/legacy.sh src/legacy.sh
& $git -C $repoDir add -A
& $git -C $repoDir -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q -m head

function Invoke-Config([string] $name, [string] $json, [int] $expected, [string] $mustSay = '') {
    $cfgFile = Join-Path $repoDir '..' ('cfg-' + [guid]::NewGuid().ToString('N') + '.json')
    $outFile = "$cfgFile.out"
    Set-Content -Encoding utf8 $cfgFile $json
    $env:CONFIG_FILE = $cfgFile; $env:BASE_SHA = $baseSha; $env:OUTPUT_FILE = $outFile
    Push-Location $repoDir
    try { $out = if (Test-Path $configScript) { (& bash $configScript 2>&1) -join "`n" } else { 'sin script' }; $code = if (Test-Path $configScript) { $LASTEXITCODE } else { -1 } }
    finally { Pop-Location }
    $written = if (Test-Path $outFile) { Get-Content -Raw $outFile } else { '' }
    Remove-Item -Force $cfgFile, $outFile -ErrorAction SilentlyContinue
    Assert-True $name ($code -eq $expected -and ($mustSay -eq '' -or ($out + $written) -match [regex]::Escape($mustSay))) "código $code; $out"
}

$common = '"project": "P", "rules": "README.md", "hunt": "h", "report": "r", "blocker": "b", "protected": ["CLAUDE.md"]'
Invoke-Config 'Configuración que cubre todo el diff: válida y con salidas' ('{' + $common + ', "areas": [{"area": "code", "title": "Código", "paths": "src tests", "focus": "f"}, {"area": "rest", "title": "Lo demás", "paths": ". :(exclude)src :(exclude)tests", "focus": "f"}]}') 0 'area_ids=code rest'
Invoke-Config 'Rojo: un archivo del diff fuera de todas las áreas (M1)' ('{' + $common + ', "areas": [{"area": "code", "title": "Código", "paths": "src tests", "focus": "f"}]}') 1 'scripts/deploy.sh'
Invoke-Config 'Rojo: un renombre esconde el borrado de una ruta sin área' ('{' + $common + ', "areas": [{"area": "code", "title": "Código", "paths": "src tests scripts", "focus": "f"}]}') 1 'old/legacy.sh'
Invoke-Config 'Rojo: configuración sin áreas' ('{' + $common + ', "areas": []}') 1
Invoke-Config 'Rojo: ids de área repetidos' ('{' + $common + ', "areas": [{"area": "a", "title": "A", "paths": ".", "focus": "f"}, {"area": "a", "title": "B", "paths": ".", "focus": "f"}]}') 1
Invoke-Config 'Rojo: falta un campo' ('{"project": "P", "areas": [{"area": "a", "title": "A", "paths": ".", "focus": "f"}]}') 1
Invoke-Config 'Rojo: no es JSON' 'esto no es json' 1
Remove-Item -Recurse -Force $repoDir

$subDir = Join-Path ([IO.Path]::GetTempPath()) ('review-sub-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory (Join-Path $subDir 'src') -Force | Out-Null
& $git -C $subDir init -q -b main
Set-Content (Join-Path $subDir 'src/a.cs') 'x'
& $git -C $subDir add -A
& $git -C $subDir -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q -m base
$subBase = (& $git -C $subDir rev-parse HEAD).Trim()
Set-Content (Join-Path $subDir '.gitmodules') "[submodule `"sub`"]`n`tpath = sub`n`turl = https://example.invalid/sub.git`n`tignore = all"
& $git -C $subDir add .gitmodules
& $git -C $subDir update-index --add --cacheinfo "160000,$subBase,sub"
& $git -C $subDir -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q -m head
$repoDir = $subDir; $baseSha = $subBase
Invoke-Config 'Rojo: un submódulo fuera de las áreas, aunque .gitmodules diga ignore = all' ('{' + $common + ', "areas": [{"area": "code", "title": "Código", "paths": "src .gitmodules", "focus": "f"}]}') 1 'sub'
Remove-Item -Recurse -Force $subDir

# El workflow
$wf = Get-Content -Raw -Encoding utf8 (Join-Path $root '.github/workflows/claude-code-review.yml')
Assert-True 'El workflow lee la configuración desde el SHA de la base' ($wf -match 'git show "\$BASE_SHA:\.github/claude-review\.json"')
Assert-True 'El workflow lee el script de la configuración desde el SHA de la base' ($wf -match 'git show "\$BASE_SHA:\.github/scripts/claude-review-config\.sh"')
Assert-True 'El workflow lee el script del veredicto desde el SHA de la base' ($wf -match 'git show "\$BASE_SHA:\.github/scripts/claude-review-summary\.sh"')
Assert-True 'El diff de cada área parte del SHA de la base del evento' ($wf -match 'git merge-base "\$BASE_SHA" HEAD' -and $wf -notmatch 'origin/\$BASE_REF')
$areaDiff = [regex]::Match($wf, '(?ms)^      - name: Build the area.s diff\r?\n(.*?)(?=^      - name: )').Groups[1].Value
Assert-True 'El diff de cada área no oculta submódulos ni usa filtros de .gitattributes' ($areaDiff -match 'git diff --find-renames --ignore-submodules=none -a --no-textconv --no-ext-diff "\$base" HEAD' -and $areaDiff -match 'git diff --find-renames --ignore-submodules=none --numstat')
Assert-True 'La cobertura no oculta submódulos' ((Get-Content -Raw $configScript) -match '(?s)--ignore-submodules=none --no-renames --name-only "\$base" HEAD \|.*--ignore-submodules=none --no-renames --name-only "\$base" HEAD --')
# Fuera de comentarios y de las líneas `git show "$BASE_SHA:…" > "$RUNNER_TEMP/…"`, el workflow no puede nombrar la
# configuración ni los scripts de la cabeza: lo que se ejecuta es la copia de la base en $RUNNER_TEMP.
$code = ($wf -split "`n" | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
$fetches = @([regex]::Matches($code, 'git show "\$BASE_SHA:\.github/(claude-review\.json|scripts/claude-review-(config|summary)\.sh)" > "\$RUNNER_TEMP/[\w.-]+"'))
Assert-True 'La configuración y los dos scripts se copian de la base a $RUNNER_TEMP' ($fetches.Count -eq 3)
$rest = $code
foreach ($f in $fetches) { $rest = $rest.Replace($f.Value, '') }
Assert-True 'El workflow no usa la configuración ni los scripts de la cabeza del PR' ($rest -notmatch '\.github/(claude-review\.json|scripts/)') (([regex]::Matches($rest, '.*\.github/(claude-review\.json|scripts/).*') | ForEach-Object { $_.Value.Trim() }) -join ' / ')
Assert-True 'Se ejecutan las copias de la base' ($rest -match 'CONFIG_FILE="\$RUNNER_TEMP/claude-review\.json"[^\n]*bash "\$RUNNER_TEMP/claude-review-config\.sh"' -and $rest -match 'bash "\$RUNNER_TEMP/claude-review-summary\.sh"')
# Pasos en rojo: cada uno con su condición y terminando en exit 1 (no solo su nombre).
function Get-Step([string] $title) { [regex]::Match($wf, '(?ms)^      - name: ' + [regex]::Escape($title) + '\r?\n(.*?)(?=^      - name: |\z)').Groups[1].Value }
$noReview = Get-Step 'Sin revisión posible'
Assert-True 'Forks y Dependabot terminan en rojo (cambio 4)' ($noReview -match "head\.repo\.full_name != github\.repository" -and $noReview -match "github\.actor == 'dependabot\[bot\]'" -and $noReview -match '(?m)^\s+exit 1\s*$')
$reviewJob = [regex]::Match($wf, '(?ms)^  claude-review:\r?\n(.*?)(?=^    steps:)').Groups[1].Value
Assert-True 'El job claude-review corre aunque config o las áreas fallen (no se omite)' ($reviewJob -match '(?m)^    if: \$\{\{ !cancelled\(\) \}\}\s*$')
$save = Get-Step "Save the area's result"
Assert-True 'Una área sin archivo de ejecución queda «not-run», no «empty»' ($save -match '(?m)^\s+status=not-run\s*$' -and ([regex]::Matches($save, 'status=empty')).Count -eq 1 -and $save -match '"\$EMPTY" = true \]; then\s+status=empty')
Assert-True 'Solo un resultado con el esquema completo cuenta como «reviewed»' ($save -match '\.blocker, \.major, \.minor' -and $save -match '\.incomplete \| type == "boolean"')
Assert-True 'Un resultado de una action fallida no cuenta como «reviewed»' ($save -match 'elif \[ "\$OUTCOME" = success \] && \[ -n "\$RESULT" \]')
$publish = Get-Step 'Publish review summary'
Assert-True 'El resumen se publica también si config falló (no queda el comentario viejo)' ($publish -match '(?m)^        if: >-\s+always\(\) &&')
$checkout = [regex]::Match([regex]::Match($wf, '(?ms)^  claude-review:\r?\n(.*)\z').Groups[1].Value, '(?ms)^      - name: Checkout repository\r?\n(.*?)(?=^      - name: )').Groups[1].Value
Assert-True 'El checkout del job claude-review también corre después de un paso en rojo' ($checkout -match '(?m)^        if: >-\s+always\(\) &&')
$download = Get-Step "Download the areas' results"
Assert-True 'La descarga de resultados también corre después de un paso en rojo' ($download -match '(?m)^        if: >-\s+always\(\) &&')
Assert-True 'Sin el script en la base, el resumen dice «Revisión no realizada» y el check queda en rojo' ($publish -match 'if ! git show "\$BASE_SHA:\.github/scripts/claude-review-summary\.sh"' -and $publish -match 'Revisión no realizada')
$badConfig = Get-Step 'Configuración no disponible'
Assert-True 'Un job config fallido deja el check en rojo (B1)' ($badConfig -match "needs\.config\.result != 'success'" -and $badConfig -match '(?m)^\s+exit 1\s*$')
Assert-True 'La matriz de áreas sale de la configuración' ($wf -match 'fromJSON\(needs\.config\.outputs\.areas\)')
Assert-True 'El prompt no tiene texto propio de ForgeMind' ($wf -notmatch 'SPEC-001|PLAN-001|ForgeMind is a')

# Los pasos del workflow por comportamiento: se extraen del YAML y se ejecutan con un GITHUB_OUTPUT, un RUNNER_TEMP y
# un `gh` simulados, sin llamar a GitHub ni a ningún proveedor real.
# Un bloque del paso (env:, run: | o if: >-): las líneas con más sangría que su clave, sin esa sangría.
function Get-StepBlock([string] $step, [string] $header) {
    $lines = $step -split '\r?\n'
    $start = [array]::IndexOf(($lines | ForEach-Object { $_ -match ('^        ' + $header + '\s*$') }), $true)
    if ($start -lt 0) { return @() }
    $block = @()
    for ($i = $start + 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^          ') { $block += $lines[$i].Substring(10) }
        elseif ($lines[$i] -match '^\s*$') { $block += '' }
        else { break }
    }
    while ($block.Count -gt 0 -and $block[-1] -eq '') { $block = $block[0..($block.Count - 2)] }
    , $block
}
function Get-StepEnv([string] $step) {
    $vars = @{}
    foreach ($line in (Get-StepBlock $step 'env:')) {
        if ($line -match '^([A-Z_][A-Z0-9_]*): (.*)$') { $vars[$Matches[1]] = $Matches[2].Trim() }
    }
    $vars
}
function Get-StepRun([string] $step) { (Get-StepBlock $step 'run: \|') -join "`n" }
function Get-StepIf([string] $step) {
    $folded = Get-StepBlock $step 'if: >-'
    if ($folded.Count -gt 0) { return ($folded -join ' ').Trim() }
    [regex]::Match($step, '(?m)^        if: (.+?)\s*$').Groups[1].Value
}

# Evalúa una condición `if:` de GitHub Actions con un contexto simulado. Solo admite lo que usa este workflow:
# contextos, true, false, literales entre comillas simples, ==, !=, &&, ||, !, paréntesis y las funciones de estado
# always(), success(), failure() y cancelled(). Un contexto que el escenario no define es un error, para que una
# condición nueva no se evalúe a ciegas. Como en Actions, sin función de estado se antepone success() &&. && y || en
# el mismo nivel de paréntesis se rechazan: en Actions && va antes que ||, y en PowerShell -and y -or tienen la misma
# precedencia.
function Test-Condition([string] $expr, [hashtable] $ctx) {
    $e = $expr.Trim()
    if ($e -match '^\$\{\{(.*)\}\}$') { $e = $Matches[1] }
    $tokens = "'[^']*'|\b(?:true|false)\b|\b(?:github|needs|steps|matrix|inputs|env|secrets|vars)\.[\w.\[\]-]+"
    $statusFunctions = 'always()', 'success()', 'failure()', 'cancelled()'
    $skeleton = [regex]::Replace($e, $tokens, ' ')
    if (-not ($statusFunctions | Where-Object { $skeleton.Contains($_) })) { $e = "success() && ($e)"; $skeleton = "success() && ($skeleton)" }
    foreach ($f in $statusFunctions) { $skeleton = $skeleton.Replace($f, ' ') }
    if ($skeleton -notmatch '^[\s()!=&|]*$') { throw "expresión no admitida: $expr" }
    $levels = [Collections.Generic.List[object]]::new(); $levels.Add(@{})
    foreach ($op in [regex]::Matches($skeleton, '\(|\)|&&|\|\|')) {
        switch ($op.Value) {
            '(' { $levels.Add(@{}) }
            ')' { if ($levels.Count -eq 1) { throw "paréntesis sin abrir: $expr" }; $levels.RemoveAt($levels.Count - 1) }
            default { $levels[$levels.Count - 1][$op.Value] = $true; if ($levels[$levels.Count - 1].Count -gt 1) { throw "&& y || mezclados sin paréntesis: $expr" } }
        }
    }
    $e = [regex]::Replace($e, $tokens, {
            param($m)
            $v = $m.Value
            if ($v.StartsWith("'")) { return $v }
            if ($v -ceq 'true' -or $v -ceq 'false') { return '$' + $v }
            if (-not $ctx.ContainsKey($v)) { throw "contexto sin valor en el escenario: $v" }
            $val = $ctx[$v]
            if ($val -is [bool]) { if ($val) { '$true' } else { '$false' } } else { "'" + ([string]$val).Replace("'", "''") + "'" }
        })
    foreach ($key in 'success', 'cancelled') { if ($ctx[$key] -isnot [bool]) { throw "el escenario no define «$key»" } }
    $bool = { param($b) if ($b) { '$true' } else { '$false' } }
    $e = $e.Replace('always()', '$true').Replace('cancelled()', (& $bool $ctx['cancelled']))
    $e = $e.Replace('success()', (& $bool $ctx['success'])).Replace('failure()', (& $bool (-not $ctx['success'])))
    $e = [regex]::Replace($e, "'(?:[^']|'')*'|!=|==|&&|\|\||!", {
            param($m)
            switch ($m.Value) { '!=' { ' -ne ' } '==' { ' -eq ' } '&&' { ' -and ' } '||' { ' -or ' } '!' { ' -not ' } default { $m.Value } }
        })
    [bool](Invoke-Expression $e)
}

$scenario = @{
    'github.event.pull_request.draft'               = $false
    'github.event.pull_request.head.repo.full_name' = 'dueño/repo'
    'github.repository'                             = 'dueño/repo'
    'github.actor'                                  = 'dueño'
    'needs.config.result'                           = 'success'
    'needs.review.result'                           = 'success'
    # El estado de lo anterior: de los pasos previos del job para un `if:` de paso, de los jobs de needs para uno de
    # job. success() es este valor, failure() su contrario.
    'success'                                       = $true
    'cancelled'                                     = $false
}
function New-Scenario([hashtable] $changes) { $s = $scenario.Clone(); foreach ($k in $changes.Keys) { $s[$k] = $changes[$k] }; $s }
function Assert-Condition([string] $name, [string] $expr, [hashtable] $ctx, [bool] $expected) {
    $got = $null; $err = ''
    try { $got = Test-Condition $expr $ctx } catch { $err = $_.Exception.Message }
    Assert-True $name ($err -eq '' -and $got -eq $expected) "condición «$expr» → $(if ($err) { $err } else { $got })"
}
function Assert-ConditionRejected([string] $name, [string] $expr, [hashtable] $ctx) {
    $got = $null; $err = ''
    try { $got = Test-Condition $expr $ctx } catch { $err = $_.Exception.Message }
    Assert-True $name ($err -ne '') "condición «$expr» → $got, sin error"
}

# El evaluador mismo. En Actions, && va antes que ||: una mezcla sin paréntesis se rechaza en lugar de evaluarse con
# la precedencia de PowerShell, que es la misma para -and y -or. Y un `if:` sin función de estado lleva un success()
# implícito: con un paso anterior en rojo, no corre.
Assert-ConditionRejected 'Evaluador: rechaza && y || mezclados sin paréntesis' 'true || false && false' $scenario
Assert-Condition 'Evaluador: respeta los paréntesis (true || false) && false' '(true || false) && false' $scenario $false
Assert-Condition 'Evaluador: respeta los paréntesis true || (false && false)' 'true || (false && false)' $scenario $true
Assert-Condition 'Evaluador: sin función de estado, un paso anterior en rojo no deja correr (success() implícito)' "github.actor != 'x'" (New-Scenario @{ success = $false }) $false
Assert-Condition 'Evaluador: sin función de estado y todo en verde, corre' "github.actor != 'x'" (New-Scenario @{ success = $true }) $true
Assert-Condition 'Evaluador: always() quita el success() implícito' "always() && github.actor != 'x'" (New-Scenario @{ success = $false }) $true
Assert-Condition 'Evaluador: failure() con un paso anterior en rojo' 'failure()' (New-Scenario @{ success = $false }) $true
Assert-Condition 'Evaluador: success() explícito con un paso anterior en rojo' 'success()' (New-Scenario @{ success = $false }) $false

# Ejecuta un script de paso con bash como lo hace Actions (bash --noprofile --norc -eo pipefail) y con estas variables.
function Invoke-StepScript([string] $script, [hashtable] $vars, [string] $cwd) {
    $file = Join-Path ([IO.Path]::GetTempPath()) ('step-' + [guid]::NewGuid().ToString('N') + '.sh')
    [IO.File]::WriteAllText($file, $script + "`n")
    $saved = @{}
    foreach ($k in $vars.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $vars[$k]) }
    Push-Location $cwd
    try { $out = (& bash --noprofile --norc -eo pipefail $file 2>&1) -join "`n"; $code = $LASTEXITCODE }
    finally {
        Pop-Location
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
        Remove-Item -Force $file
    }
    [pscustomobject]@{ Code = $code; Output = $out }
}

# M1: los tres pasos que leen la base tienen BASE_SHA = el SHA de la base del evento. Con head.sha, el diff de área
# saldría vacío y daría verde «no tiene cambios» sin revisión.
$baseShaExpr = '${{ github.event.pull_request.base.sha }}'
foreach ($title in 'Read the review configuration from the base', "Build the area's diff", 'Publish review summary') {
    $stepEnv = Get-StepEnv (Get-Step $title)
    Assert-True "BASE_SHA es el SHA de la base del evento en «$title»" ($stepEnv['BASE_SHA'] -ceq $baseShaExpr) "vale «$($stepEnv['BASE_SHA'])»"
}

# Un repositorio temporal: base1 sin el script del veredicto; base2 con él, con la configuración (área «base») y con
# el script de la configuración; y la cabeza, que cambia src/ y reemplaza la configuración (área «cabeza») y su script
# por otros, para que se note si un paso los lee de la cabeza.
$stepRepo = Join-Path ([IO.Path]::GetTempPath()) ('review-steps-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $stepRepo | Out-Null
& $git -C $stepRepo init -q -b main
Set-Content (Join-Path $stepRepo 'README.md') 'x'
& $git -C $stepRepo add -A
& $git -C $stepRepo -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q -m base1
$base1 = (& $git -C $stepRepo rev-parse HEAD).Trim()
New-Item -ItemType Directory (Join-Path $stepRepo '.github/scripts') -Force | Out-Null
Copy-Item $summary (Join-Path $stepRepo '.github/scripts/claude-review-summary.sh')
Copy-Item $configScript (Join-Path $stepRepo '.github/scripts/claude-review-config.sh')
$stepConfig = '{"project": "P", "rules": "README.md", "hunt": "h", "report": "r", "blocker": "b", "areas": [{"area": "AREA", "title": "T", "paths": ".", "focus": "f"}]}'
Set-Content -Encoding utf8 (Join-Path $stepRepo '.github/claude-review.json') $stepConfig.Replace('AREA', 'base')
& $git -C $stepRepo add -A
& $git -C $stepRepo -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q -m base2
$base2 = (& $git -C $stepRepo rev-parse HEAD).Trim()
New-Item -ItemType Directory (Join-Path $stepRepo 'src') | Out-Null
Set-Content (Join-Path $stepRepo 'src/a.cs') 'x'
Set-Content -Encoding utf8 (Join-Path $stepRepo '.github/claude-review.json') $stepConfig.Replace('AREA', 'cabeza')
[IO.File]::WriteAllText((Join-Path $stepRepo '.github/scripts/claude-review-config.sh'), "echo area_ids=script-de-la-cabeza >> `"`$OUTPUT_FILE`"`n")
& $git -C $stepRepo add -A
& $git -C $stepRepo -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q -m head

# «Read the review configuration from the base»: la configuración y su script salen de BASE_SHA, aunque el script
# del paso cambie BASE_SHA o lea otra ruta.
$readRun = Get-StepRun (Get-Step 'Read the review configuration from the base')
$readTemp = Join-Path ([IO.Path]::GetTempPath()) ('runner-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $readTemp | Out-Null
$readOut = Join-Path $readTemp 'github-output'
New-Item -ItemType File $readOut | Out-Null
$r = Invoke-StepScript $readRun @{ BASE_SHA = $base2; RUNNER_TEMP = $readTemp; GITHUB_OUTPUT = $readOut } $stepRepo
$written = Get-Content -Raw $readOut
Remove-Item -Recurse -Force $readTemp
Assert-True 'Read config: las salidas salen de la configuración y el script de la base' ($r.Code -eq 0 -and $written -match '(?m)^area_ids=base\s*$' -and $written -notmatch 'cabeza') "código $($r.Code); salida «$written»; $($r.Output)"

# «Build the area's diff»: `empty` sale de la lista de archivos del área.
$diffRun = Get-StepRun (Get-Step "Build the area's diff")
function Invoke-DiffStep([string] $name, [string] $paths, [string] $expected) {
    $outFile = Join-Path ([IO.Path]::GetTempPath()) ('out-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType File $outFile | Out-Null
    $r = Invoke-StepScript $diffRun @{ AREA_PATHS = $paths; BASE_SHA = $base2; GITHUB_OUTPUT = $outFile } $stepRepo
    $written = Get-Content -Raw $outFile
    Remove-Item -Force $outFile; Remove-Item -Recurse -Force (Join-Path $stepRepo '.claude-review') -ErrorAction SilentlyContinue
    Assert-True $name ($r.Code -eq 0 -and $written -match "(?m)^empty=$expected\s*$" -and ([regex]::Matches($written, 'empty=')).Count -eq 1) "código $($r.Code); salida «$written»; $($r.Output)"
}
Invoke-DiffStep 'Diff de área: un área con cambios da empty=false' 'src' 'false'
Invoke-DiffStep 'Diff de área: un área sin cambios da empty=true' 'docs' 'true'

# «Save the area's result»: solo una action exitosa con un resultado que cumple el esquema queda «reviewed».
$saveRun = Get-StepRun $save
$validResult = '{"blocker":0,"major":0,"minor":1,"incomplete":false,"skipped":[],"summary":"MINOR x"}'
function Invoke-SaveStep([string] $name, [hashtable] $vars, [string] $expected) {
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('runner-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $temp | Out-Null
    $all = @{ AREA = 'a'; TITLE = 'A'; EMPTY = 'false'; OUTCOME = 'success'; EXECUTION_FILE = '/tmp/exec.json'; RESULT = $validResult; RUNNER_TEMP = $temp }
    foreach ($k in $vars.Keys) { $all[$k] = $vars[$k] }
    $r = Invoke-StepScript $saveRun $all $stepRepo
    $file = Join-Path $temp 'claude-review-result/a.json'
    $saved = if (Test-Path $file) { Get-Content -Raw $file | ConvertFrom-Json } else { $null }
    Remove-Item -Recurse -Force $temp
    Assert-True $name ($r.Code -eq 0 -and $saved -and $saved.status -ceq $expected -and $saved.area -eq 'a') "código $($r.Code); estado «$($saved.status)»; $($r.Output)"
}
Invoke-SaveStep 'Save: un área sin cambios queda «empty»' @{ EMPTY = 'true'; OUTCOME = 'skipped'; EXECUTION_FILE = ''; RESULT = '' } 'empty'
Invoke-SaveStep 'Save: una action exitosa con el esquema completo queda «reviewed»' @{} 'reviewed'
Invoke-SaveStep 'Save: una action fallida con un resultado válido queda «failed»' @{ OUTCOME = 'failure' } 'failed'
Invoke-SaveStep 'Save: una action cancelada con un resultado válido queda «failed»' @{ OUTCOME = 'cancelled' } 'failed'
Invoke-SaveStep 'Save: un resultado con un conteo de texto queda «failed»' @{ RESULT = '{"blocker":"1","major":0,"minor":0,"incomplete":false,"skipped":[],"summary":"x"}' } 'failed'
Invoke-SaveStep 'Save: una action exitosa sin archivo de ejecución queda «not-run»' @{ EXECUTION_FILE = ''; RESULT = '' } 'not-run'
Invoke-SaveStep 'Save: un diff que no se calculó queda «failed», no «empty»' @{ EMPTY = ''; OUTCOME = 'skipped'; EXECUTION_FILE = ''; RESULT = '' } 'failed'

# «Publish review summary»: el código de salida es el del veredicto, y el comentario se crea o se actualiza.
$publishRun = Get-StepRun $publish
$publishEnv = Get-StepEnv $publish
$fakeBin = Join-Path ([IO.Path]::GetTempPath()) ('fake-gh-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $fakeBin | Out-Null
$fakeGh = Join-Path $fakeBin 'gh'
[IO.File]::WriteAllText($fakeGh, (@(
            '#!/usr/bin/env bash'
            'printf ''%s\n'' "$*" >> "$GH_LOG"'
            'case "$1 $2" in'
            '  "api --paginate") if [ -n "$GH_EXISTING_ID" ]; then echo "$GH_EXISTING_ID"; fi; exit 0 ;;'
            '  "api -X") for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$GH_POSTED" ;; esac; done; exit 0 ;;'
            '  "pr comment") while [ $# -gt 0 ]; do if [ "$1" = --body-file ]; then cp "$2" "$GH_POSTED"; fi; shift; done; exit 0 ;;'
            'esac'
            'echo "gh simulado: llamada inesperada: $*" >&2'
            'exit 1'
        ) -join "`n") + "`n")
if (-not $IsWindows) { & chmod +x $fakeGh }

function Invoke-PublishStep([string] $name, [hashtable[]] $results, [string] $baseSha, [string] $existingId, [int] $expected, [string] $mustSay, [string] $mustCall) {
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('runner-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory (Join-Path $temp 'claude-review-results') -Force | Out-Null
    foreach ($res in $results) { ($res | ConvertTo-Json -Compress) | Set-Content -Encoding utf8 (Join-Path $temp "claude-review-results/$($res.area).json") }
    $log = Join-Path $temp 'gh.log'; $posted = Join-Path $temp 'posted.md'
    $vars = @{
        GH_TOKEN = 'simulado'; GH_REPO = 'dueño/repo'; GITHUB_REPOSITORY = 'dueño/repo'; PR = '1'
        BASE_SHA = $baseSha; HEAD_SHA = 'abc1234'; REVIEW_AREAS = (@($results | ForEach-Object { $_.area }) -join ' ')
        RUNNER_TEMP = $temp; GH_LOG = $log; GH_POSTED = $posted; GH_EXISTING_ID = $existingId
        PATH = $fakeBin + [IO.Path]::PathSeparator + $env:PATH
    }
    $r = Invoke-StepScript $publishRun $vars $stepRepo
    $calls = if (Test-Path $log) { Get-Content -Raw $log } else { '' }
    $body = if (Test-Path $posted) { Get-Content -Raw $posted } else { '' }
    Remove-Item -Recurse -Force $temp
    Assert-True $name ($r.Code -eq $expected -and $body.StartsWith('<!-- claude-code-review -->') -and $body -match [regex]::Escape($mustSay) -and $calls -match $mustCall) "código $($r.Code); llamadas «$calls»; $($r.Output)"
}
Assert-True 'Publish recibe las variables que el script necesita' (@('GH_TOKEN', 'PR', 'BASE_SHA', 'HEAD_SHA', 'REVIEW_AREAS' | Where-Object { -not $publishEnv.ContainsKey($_) }).Count -eq 0)
$blockerResult = $clean.Clone(); $blockerResult.blocker = 1
Invoke-PublishStep 'Publish: un BLOCKER deja el paso en rojo y crea el comentario' @($blockerResult) $base2 '' 1 '**BLOCKER** 1' '(?m)^pr comment 1 --body-file'
Invoke-PublishStep 'Publish: un BLOCKER deja el paso en rojo aunque actualice el comentario' @($blockerResult) $base2 '42' 1 '**BLOCKER** 1' '(?m)^api -X PATCH repos/dueño/repo/issues/comments/42'
Invoke-PublishStep 'Publish: una revisión limpia deja el paso en verde' @($clean) $base2 '' 0 'Commit evaluado: `abc1234`' '(?m)^pr comment 1'
Invoke-PublishStep 'Publish: un área que no corrió deja el paso en rojo' @($clean, @{ area = 'b'; title = 'B'; status = 'not-run' }) $base2 '' 1 'Claude no corrió en' '(?m)^pr comment 1'
Invoke-PublishStep 'Publish: sin el script en la base, «Revisión no realizada» y rojo' @($clean) $base1 '' 1 'Revisión no realizada' '(?m)^pr comment 1'
Remove-Item -Recurse -Force $stepRepo, $fakeBin

# Las condiciones del job claude-review, evaluadas: el resumen se publica también cuando config o las áreas fallaron,
# para no dejar a la vista el de un commit anterior; en borradores, forks y Dependabot no.
$reviewJobIf = [regex]::Match($reviewJob, '(?m)^    if: (.+?)\s*$').Groups[1].Value
Assert-Condition 'El job claude-review corre con config fallido' $reviewJobIf (New-Scenario @{ 'needs.config.result' = 'failure'; 'needs.review.result' = 'skipped'; success = $false }) $true
Assert-Condition 'El job claude-review no corre en un run cancelado' $reviewJobIf (New-Scenario @{ cancelled = $true }) $false
# En el job claude-review, «Configuración no disponible», «Borrador sin revisar» y «Sin revisión posible» fallan antes
# de estos pasos en sus escenarios: success() es falso ahí.
$failedRuns = @{
    'config fallido'   = New-Scenario @{ 'needs.config.result' = 'failure'; 'needs.review.result' = 'skipped'; success = $false }
    'un área fallida'  = New-Scenario @{ 'needs.review.result' = 'failure' }
    'todo en verde'    = New-Scenario @{}
}
$noPublish = @{
    'un borrador'  = New-Scenario @{ 'github.event.pull_request.draft' = $true; 'needs.config.result' = 'skipped'; 'needs.review.result' = 'skipped'; success = $false }
    'un fork'      = New-Scenario @{ 'github.event.pull_request.head.repo.full_name' = 'otro/repo'; 'needs.config.result' = 'skipped'; 'needs.review.result' = 'skipped'; success = $false }
    'Dependabot'   = New-Scenario @{ 'github.actor' = 'dependabot[bot]'; 'needs.config.result' = 'skipped'; 'needs.review.result' = 'skipped'; success = $false }
}
foreach ($pair in @(@('Publish review summary', $publish), @('Checkout repository (claude-review)', $checkout), @("Download the areas' results", $download))) {
    $cond = Get-StepIf $pair[1]
    foreach ($k in $failedRuns.Keys) { Assert-Condition "«$($pair[0])» corre con $k" $cond $failedRuns[$k] $true }
    foreach ($k in $noPublish.Keys) { Assert-Condition "«$($pair[0])» no corre en $k" $cond $noPublish[$k] $false }
}

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
