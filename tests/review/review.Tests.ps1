# Pruebas de la revisión automática por proyecto (PLAN-003 §6, cambios 2, 3 y 4; F3).
# - La configuración del proyecto (.github/claude-review.json) tiene áreas válidas y documentos de reglas que existen.
# - El veredicto (.github/scripts/claude-review-summary.sh) pone el check en rojo con BLOCKER, con MAJOR, con la
#   revisión incompleta, con un área que no corrió o con un resultado que falta; y en verde solo con una revisión
#   completa sin BLOCKER ni MAJOR.
# - La configuración se valida y sus áreas tienen que cubrir todo el diff (.github/scripts/claude-review-config.sh).
# - El workflow lee la configuración y los scripts desde el SHA de la base del evento, no desde la cabeza del PR, y
#   un job config fallido deja el check en rojo.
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

Write-Host ""
Write-Host "$($count - $failures) de $count casos correctos"
if ($failures -gt 0) { exit 1 }
