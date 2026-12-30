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

# /implementar: cada garantía se revisa en el paso o la sección donde vive, no en todo el texto, para que no la
# cumpla una mención en la tabla de errores comunes. Las reglas viven en Test-ImplementarText, que recibe el texto
# de la skill; los fixtures de más abajo quitan una garantía cada uno y tienen que fallar solo en su regla.
function Get-NumberedStep([string] $section, [int] $n) {
    # El paso N de una lista numerada: su primera línea y las siguientes en blanco o con sangría.
    [regex]::Match($section, '(?m)^' + $n + '\. [^\r\n]*(?:\r?\n(?:[ \t][^\r\n]*|[ \t]*(?=\r?$)))*').Value
}

function Get-CodeBlocks([string] $text) {
    @([regex]::Matches($text, '(?ms)^[ \t]*```[^\n]*\n(?<c>.*?)^[ \t]*```') | ForEach-Object { $_.Groups['c'].Value })
}

function Test-ImplementarText([string] $SkillText) {
    $results = [System.Collections.Generic.List[object]]::new()
    function Add-Check([string] $clave, [string] $nombre, [bool] $ok) {
        $results.Add([pscustomobject]@{ Clave = $clave; Nombre = $nombre; Ok = $ok })
    }
    $text = $SkillText -replace '\r\n', "`n"
    $intro = [regex]::Match($text, '(?ms)^# [^\n]*\n(.*?)(?=^## )').Groups[1].Value
    $before = Get-Section $text 'Antes de empezar'
    $pr = Get-Section $text 'PR'
    $protected = Get-Section $text 'Rutas protegidas'
    $branchStep = Get-NumberedStep $before 3
    $pushStep = Get-NumberedStep $pr 1
    $ciStep = Get-NumberedStep $pr 3
    $readyStep = Get-NumberedStep $pr 4
    $reviewStep = Get-NumberedStep $pr 5
    $done = [regex]::Match($pr, '(?m)^El PR queda terminado cuando[^\n]*').Value

    # Antes de empezar, paso 3: rama sin seguimiento de origin/main, para que un push sin destino no vaya a main.
    Add-Check 'rama-sin-tracking' '/implementar, «Antes de empezar» paso 3: worktree add --no-track con la rama tNN desde origin/main' (
        @(Get-CodeBlocks $branchStep | Where-Object { $_ -match 'git -C \S+ worktree add --no-track \S+ -b tNN-[\w-]+ origin/main(?=\s|$)' }).Count -gt 0 -and
        # Ningún bloque de la skill crea otra rama o worktree desde origin/main sin --no-track.
        @(Get-CodeBlocks $text | ForEach-Object { [regex]::Matches($_, '(?m)^.*(?:\bworktree\s+add\b|\bswitch\b(?:\s+-\S+)*?\s+(?:-[a-zA-Z]*[cC]\b|--create\b|--force-create\b)|\bcheckout\b(?:\s+-\S+)*?\s+-[a-zA-Z]*[bB]\b|\bbranch\b).*\borigin/main\b.*$') } |
            Where-Object { $_.Value -notmatch '--no-track' }).Count -eq 0)

    # PR, paso 1: push nombrando la rama, nunca a secas.
    Add-Check 'push-explicito' '/implementar, «PR» paso 1: git push -u origin tNN-… y nunca git push a secas ni a main' (
        @(Get-CodeBlocks $pushStep | Where-Object { $_ -match '(?m)^\s*git push -u origin tNN-[\w-]+\s*$' }).Count -gt 0 -and
        $pushStep -match 'Nunca `git push` a secas ni a `main`' -and
        @(Get-CodeBlocks $text | ForEach-Object { [regex]::Matches($_, '(?m)^.*\bgit(?:\.exe)?(?:\s+(?:-[Cc]\s*\S+|--?[A-Za-z]\S*(?:\s+[^-\s]\S*)?))*\s+push\b.*$') } |
            Where-Object { $_.Value -notmatch '^\s*git push -u origin tNN-[\w-]+\s*$' }).Count -eq 0)

    # PR, paso 3: el rojo de claude-review se excluye solo en borrador.
    Add-Check 'excepcion-solo-borrador' '/implementar, «PR» paso 3: el rojo de claude-review se excluye solo mientras el PR está en borrador' (
        $ciStep -match '\*\*Mientras el PR está en borrador,\*\* «la CI» son todos los checks salvo el de la revisión automática \(`claude-review`' -and
        $ciStep -match 'Esta excepción termina al marcar el PR como listo')

    # PR, paso 4: la mutación de GraphQL es el camino normal; el endpoint ccr, solo en la nube.
    $readyBlocks = @(Get-CodeBlocks $readyStep)
    Add-Check 'listo-graphql' '/implementar, «PR» paso 4: el camino normal es la mutación markPullRequestReadyForReview' (
        $readyBlocks.Count -gt 0 -and $readyBlocks[0] -match 'gh api graphql -f query=''mutation[^\n]*markPullRequestReadyForReview' -and
        $readyBlocks[0] -notmatch 'ccr')
    $ccrLines = @($text -split '\n' | Where-Object { $_ -match '/ccr/' })
    Add-Check 'ccr-solo-nube' '/implementar: el endpoint ccr solo aparece para una sesión de Claude Code en la nube' (
        $readyStep -match 'En una sesión de Claude Code en la nube, donde GraphQL está bloqueado, se usa el endpoint que da su proxy: `gh api -X POST repos/OWNER/REPO/pulls/N/ccr/ready_for_review`' -and
        @($ccrLines | Where-Object { $_ -notmatch 'en la nube' }).Count -eq 0)

    # PR, paso 5: tope de tres rondas de corrección; al llegar, se detiene y reporta sin pedir el merge.
    Add-Check 'tope-rondas' '/implementar, «PR» paso 5: tope de tres rondas con BLOCKER o MAJOR, y después se detiene sin pedir el merge' (
        $reviewStep -match '\*\*Tope de tres rondas\*\* de corrección con BLOCKER o MAJOR' -and
        $reviewStep -match 'se detiene y reporta el estado exacto[^\n]*\*\*sin pedir el merge\*\*' -and
        $reviewStep -match 'Las rondas que solo traen MINOR también tienen tope' -and
        $reviewStep -match 'se responde en el hilo por qué queda para después y se enlaza el issue que lo sigue' -and
        $reviewStep -match 'El contador vive en el PR \(un comentario con el head, los hallazgos y la ronda\), así que no se reinicia al relanzar la sesión, al cambiar de agente ni con otro push de la misma corrección')

    # Terminado: todos los checks en verde y la revisión completa antes de pedir el merge.
    Add-Check 'terminado-completo' '/implementar: pide el merge solo con todos los checks en verde, claude-review incluido, y la revisión completa' (
        $done -match '\*\*todos\*\* los checks del último commit están en verde, incluido `claude-review`' -and
        $done -match 'la revisión cubrió todo el diff \(sin «Revisión incompleta»\)' -and
        $done -match 'no quedan BLOCKER ni MAJOR abiertos\. Solo en ese caso se reporta al propietario para que lo fusione')

    # Rutas protegidas: no las edita, y si el propietario agrega el archivo, retoma desde el paso 3 sobre el head nuevo.
    $paths = '`.github/workflows/`', '`.claude/`', '`.githooks/`', '`CLAUDE.md`', '`.mcp.json`', '`CODEOWNERS`'
    $noEdit = [regex]::Match($protected, '(?m)^La fábrica \*\*no edita\*\*[^\n]*').Value
    Add-Check 'no-edita-protegidas' '/implementar, «Rutas protegidas»: no edita ninguna de las seis rutas ni la configuración de la revisión, y no escribe el archivo protegido' (
        @($paths | Where-Object { -not $noEdit.Contains($_) }).Count -eq 0 -and
        $noEdit.Contains('ni la configuración de la revisión automática') -and
        (Get-NumberedStep $protected 2) -match '^2\. No escribas el archivo protegido\.')
    Add-Check 'retoma-head-nuevo' '/implementar, «Rutas protegidas»: con el archivo del propietario retoma desde el paso 3 sobre el head nuevo' (
        $protected -match 'retoma desde el paso 3 de «PR» sobre el head nuevo' -and
        $protected -match 'corre la CI, marca el PR como listo \(paso 4\) y atiende la revisión del resto del diff \(paso 5\)' -and
        $protected -match 'Una edición del propietario invalida la CI y la revisión previas' -and
        $protected -match 'vuelve a comprobar las dependencias y compara el archivo agregado con el que propuso' -and
        $protected -match 'Los hallazgos sobre la ruta protegida no los corrige: se los devuelve al propietario en el hilo' -and
        $protected -match 'Si el archivo agregado es el propio workflow de la revisión y `claude-review` no corre o queda incompleta, hace falta otra revisión independiente completa de ese head' -and
        $protected -match 'no la condición de terminado: el PR se reporta con el check en rojo')

    # Las respuestas y los reportes en el PR llevan el cuerpo en un archivo: con -f body="…" en línea, el comando nombra
    # la ruta protegida y R4 lo toma por una escritura.
    Add-Check 'cuerpo-en-archivo' '/implementar: las respuestas y los reportes en el PR llevan el cuerpo en un archivo (-F body=@archivo)' (
        $protected -match 'se los devuelve al propietario en el hilo, con el cuerpo en un archivo \(`-F body=@archivo`' -and
        $reviewStep -match 'Ese comentario y los reportes en el PR llevan el cuerpo en un archivo \(`-F body=@archivo`\)' -and
        @(Get-CodeBlocks $text | ForEach-Object { [regex]::Matches($_, '(?m)^.*\bgh\b.*(?:(?:-f\s*|--raw-field(?:\s+|=))[''"]?body=|(?:-F\s*|--field(?:\s+|=))[''"]?body=(?!@)|\s(?:--body|-b)(?:\s|=)).*$') }).Count -eq 0)

    # No fusiona: lo dice al inicio y ningún bloque de código fusiona.
    Add-Check 'no-fusiona' '/implementar: no fusiona, y ningún bloque de código hace merge' (
        $intro -match '\*\*No fusiona:\*\* en F3 el merge lo hace el propietario' -and
        @(Get-CodeBlocks $text | Where-Object { $_ -match '/merges?\b|\bgh(?:\s+(?:-R\s*\S+|--repo(?:\s+|=)\S+|--?[A-Za-z]\S*))*\s+pr(?:\s+(?:-R\s*\S+|--repo(?:\s+|=)\S+|--?[A-Za-z]\S*))*\s+merge\b|mergePullRequest|mergeBranch|\bgit(?:\.exe)?(?:\s+(?:-[Cc]\s*\S+|--?[A-Za-z]\S*(?:\s+[^-\s]\S*)?))*\s+merge\b|auto_merge|enablePullRequestAutoMerge' }).Count -eq 0)

    $results
}

$implementarPath = Join-Path $root '.claude/skills/implementar/SKILL.md'
$implementarText = if (Test-Path $implementarPath) { Get-Content -Raw -Encoding utf8 $implementarPath } else { '' }
foreach ($check in Test-ImplementarText $implementarText) { Assert-True $check.Nombre $check.Ok }

# Fixtures de /implementar: cada uno es la skill real con un solo cambio que quita una garantía. Se arman sobre el
# texto vigente para que no se queden atrás: si el texto que reemplazan ya no aparece exactamente una vez, el caso
# falla y hay que actualizar el fixture. Cada regla tiene al menos uno; lo comprueba el caso siguiente.
$implementarFixtures = @(
    @{ Nombre = 'worktree sin --no-track'; Clave = 'rama-sin-tracking'
       Antes = 'worktree add --no-track ../repo-tNN'; Despues = 'worktree add ../repo-tNN' }
    @{ Nombre = 'un segundo worktree con seguimiento de origin/main'; Clave = 'rama-sin-tracking'
       Antes = "   git -C /ruta/al/clon worktree add --no-track ../repo-tNN -b tNN-tema-corto origin/main`n"; Despues = "   git -C /ruta/al/clon worktree add --no-track ../repo-tNN -b tNN-tema-corto origin/main`n   git -C /ruta/al/clon worktree add ../repo-tNN-b -b tNN-otra origin/main`n" }
    @{ Nombre = 'un switch -c con seguimiento de origin/main en otro bloque'; Clave = 'rama-sin-tracking'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git switch -c tNN-x origin/main`n" }
    @{ Nombre = 'worktree desde origin/main-viejo'; Clave = 'rama-sin-tracking'
       Antes = "-b tNN-tema-corto origin/main`n"; Despues = "-b tNN-tema-corto origin/main-viejo`n" }
    @{ Nombre = 'un switch -q -c con seguimiento en otro bloque'; Clave = 'rama-sin-tracking'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git -C /ruta/al/clon switch -q -c tNN-x origin/main`n" }
    @{ Nombre = 'un switch --create con seguimiento en otro bloque'; Clave = 'rama-sin-tracking'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git switch --create tNN-x origin/main`n" }
    @{ Nombre = 'un checkout --quiet -b con seguimiento en otro bloque'; Clave = 'rama-sin-tracking'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git checkout --quiet -b tNN-x origin/main`n" }
    @{ Nombre = 'worktree desde main local'; Clave = 'rama-sin-tracking'
       Antes = '-b tNN-tema-corto origin/main'; Despues = '-b tNN-tema-corto main' }
    @{ Nombre = 'push a secas'; Clave = 'push-explicito'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push`n" }
    @{ Nombre = 'sin la prohibición del push a secas'; Clave = 'push-explicito'
       Antes = 'Nunca `git push` a secas ni a `main`: '; Despues = '' }
    @{ Nombre = 'excepción de claude-review también fuera de borrador'; Clave = 'excepcion-solo-borrador'
       Antes = '**Mientras el PR está en borrador,** «la CI»'; Despues = '«La CI»' }
    @{ Nombre = 'excepción de claude-review sin final'; Clave = 'excepcion-solo-borrador'
       Antes = 'Esta excepción termina al marcar el PR como listo (paso 4). '; Despues = '' }
    @{ Nombre = 'sin la mutación de GraphQL'; Clave = 'listo-graphql'
       Antes = "gh api graphql -f query='mutation(`$id: ID!) { markPullRequestReadyForReview(input: {pullRequestId: `$id}) { pullRequest { isDraft } } }' -f id=`"`$id`""
       Despues = 'echo "$id"' }
    @{ Nombre = 'ccr dentro del bloque normal del paso 4'; Clave = 'listo-graphql'
       Antes = "   id=`$(gh api repos/OWNER/REPO/pulls/N --jq .node_id)`n"
       Despues = "   id=`$(gh api repos/OWNER/REPO/pulls/N --jq .node_id)`n   gh api -X POST repos/OWNER/REPO/pulls/N/ccr/ready_for_review  # en la nube`n" }
    @{ Nombre = 'ccr fuera de la nube en «Errores comunes»'; Clave = 'ccr-solo-nube'
       Antes = "| Fusionar el PR | En F3 fusiona el propietario |`n"
       Despues = "| Fusionar el PR | En F3 fusiona el propietario |`n| Marcar el PR como listo | ``gh api -X POST repos/OWNER/REPO/pulls/N/ccr/ready_for_review`` |`n" }
    @{ Nombre = 'sin el respaldo en la nube del paso 4'; Clave = 'ccr-solo-nube'
       Antes = "   En una sesión de Claude Code en la nube, donde GraphQL está bloqueado, se usa el endpoint que da su proxy: ``gh api -X POST repos/OWNER/REPO/pulls/N/ccr/ready_for_review``.`n"; Despues = '' }
    @{ Nombre = 'ccr como camino normal'; Clave = 'ccr-solo-nube'
       Antes = 'En una sesión de Claude Code en la nube, donde GraphQL está bloqueado, se usa el endpoint que da su proxy:'
       Despues = 'También se puede usar el endpoint:' }
    @{ Nombre = 'el contador de rondas se reinicia con la sesión'; Clave = 'tope-rondas'
       Antes = 'así que no se reinicia al relanzar la sesión, al cambiar de agente ni con otro push de la misma corrección'
       Despues = 'y empieza de nuevo en cada sesión' }
    @{ Nombre = 'el contador de rondas no vive en el PR'; Clave = 'tope-rondas'
       Antes = 'El contador vive en el PR (un comentario con el head, los hallazgos y la ronda)'; Despues = 'El contador lo lleva la sesión' }
    @{ Nombre = 'sin tope de rondas'; Clave = 'tope-rondas'
       Antes = '**Tope de tres rondas**'; Despues = '**Rondas**' }
    @{ Nombre = 'pide el merge al llegar al tope'; Clave = 'tope-rondas'
       Antes = 'lo que falta, **sin pedir el merge**'; Despues = 'lo que falta, y pide el merge' }
    @{ Nombre = 'terminado sin claude-review'; Clave = 'terminado-completo'
       Antes = '**todos** los checks del último commit están en verde, incluido `claude-review`'
       Despues = 'los checks de la CI del último commit están en verde' }
    @{ Nombre = 'terminado con la revisión incompleta'; Clave = 'terminado-completo'
       Antes = 'la revisión cubrió todo el diff (sin «Revisión incompleta»), y '; Despues = '' }
    @{ Nombre = 'sin .githooks/ en las rutas protegidas'; Clave = 'no-edita-protegidas'
       Antes = '`.claude/`, `.githooks/`, '; Despues = '`.claude/`, ' }
    @{ Nombre = 'sin la configuración de la revisión en las rutas protegidas'; Clave = 'no-edita-protegidas'
       Antes = '`CODEOWNERS` ni la configuración de la revisión automática'; Despues = 'ni `CODEOWNERS`' }
    @{ Nombre = 'escribe el archivo protegido'; Clave = 'no-edita-protegidas'
       Antes = '2. No escribas el archivo protegido.'; Despues = '2. Escribe el archivo protegido.' }
    @{ Nombre = 'no retoma sobre el head nuevo'; Clave = 'retoma-head-nuevo'
       Antes = 'retoma desde el paso 3 de «PR» sobre el head nuevo'; Despues = 'retoma desde el paso 5' }
    @{ Nombre = 'no compara el archivo agregado con el propuesto'; Clave = 'retoma-head-nuevo'
       Antes = ' y compara el archivo agregado con el que propuso'; Despues = '' }
    @{ Nombre = 'sin revisión independiente si el workflow de la revisión no corre'; Clave = 'retoma-head-nuevo'
       Antes = 'hace falta otra revisión independiente completa de ese head'; Despues = 'basta con la CI' }
    @{ Nombre = 'la edición del propietario no invalida lo previo'; Clave = 'retoma-head-nuevo'
       Antes = 'Una edición del propietario invalida la CI y la revisión previas'; Despues = 'La CI y la revisión previas siguen valiendo' }
    @{ Nombre = 'un bloque de código que fusiona'; Clave = 'no-fusiona'
       Antes = "   gh api repos/OWNER/REPO/pulls -f title="; Despues = "   gh api -X PUT repos/OWNER/REPO/pulls/N/merge -f merge_method=squash`n   gh api repos/OWNER/REPO/pulls -f title=" }
    @{ Nombre = 'un bloque que fusiona una rama por /merges'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api repos/OWNER/REPO/merges -f base=main -f head=tNN-tema-corto`n" }
    @{ Nombre = 'un bloque que fusiona con la mutación mergeBranch'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api graphql -f query='mutation { mergeBranch(input: {repositoryId: `"x`", base: `"main`", head: `"tNN`"}) { clientMutationId } }'`n" }
    @{ Nombre = 'MINOR diferido sin issue'; Clave = 'tope-rondas'
       Antes = ' y se enlaza el issue que lo sigue'; Despues = '' }
    @{ Nombre = 'terminado con BLOCKER o MAJOR abiertos'; Clave = 'terminado-completo'
       Antes = 'no quedan BLOCKER ni MAJOR abiertos. '; Despues = '' }
    @{ Nombre = 'no marca el PR como listo al retomar'; Clave = 'retoma-head-nuevo'
       Antes = 'marca el PR como listo (paso 4) y '; Despues = '' }
    @{ Nombre = 'corrige los hallazgos de la ruta protegida'; Clave = 'retoma-head-nuevo'
       Antes = 'Los hallazgos sobre la ruta protegida no los corrige: se los devuelve al propietario en el hilo'; Despues = 'Los hallazgos sobre la ruta protegida también los corrige; se los devuelve al propietario en el hilo' }
    @{ Nombre = 'un bloque con gh pr -R … merge'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh pr -R OWNER/REPO merge N --squash`n" }
    @{ Nombre = 'un bloque con gh pr --repo … merge y dos espacios'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh  pr --repo OWNER/REPO merge N`n" }
    @{ Nombre = 'la respuesta en el hilo sin el cuerpo en un archivo'; Clave = 'cuerpo-en-archivo'
       Antes = "en el hilo, con el cuerpo en un archivo (``-F body=@archivo``, como en el paso 2 de «PR»)."; Despues = 'en el hilo.' }
    @{ Nombre = 'el contador y los reportes sin el cuerpo en un archivo'; Clave = 'cuerpo-en-archivo'
       Antes = " Ese comentario y los reportes en el PR llevan el cuerpo en un archivo (``-F body=@archivo``), porque suelen nombrar rutas protegidas."; Despues = '' }
    @{ Nombre = 'un bloque que responde en el hilo con -f body= en línea'; Clave = 'cuerpo-en-archivo'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api repos/OWNER/REPO/pulls/N/comments/ID/replies -f body=`"El hallazgo queda para el propietario`"`n" }
    @{ Nombre = 'un bloque con -f "body=…" en línea'; Clave = 'cuerpo-en-archivo'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api repos/OWNER/REPO/pulls/N/comments/ID/replies -f `"body=El cambio queda para el propietario`"`n" }
    @{ Nombre = 'un bloque con --field=body= en línea'; Clave = 'cuerpo-en-archivo'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api repos/OWNER/REPO/issues/N/comments --field=body=listo`n" }
    @{ Nombre = 'un bloque con -fbody= pegado'; Clave = 'cuerpo-en-archivo'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api repos/OWNER/REPO/pulls/N/comments/ID/replies -fbody=`"queda para el propietario`"`n" }
    @{ Nombre = 'un bloque con gh issue comment --body'; Clave = 'cuerpo-en-archivo'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh issue comment N --body `"queda para el propietario`"`n" }
    @{ Nombre = 'el paso 2 con -f body=@ (no lee el archivo)'; Clave = 'cuerpo-en-archivo'
       Antes = "-F body=@/ruta/al/cuerpo.md"; Despues = "-f body=@/ruta/al/cuerpo.md" }
    @{ Nombre = 'sin tope para las rondas que solo traen MINOR'; Clave = 'tope-rondas'
       Antes = ' Las rondas que solo traen MINOR también tienen tope:'; Despues = ' Las rondas que solo traen MINOR siguen:' }
    @{ Nombre = 'el workflow de la revisión no corre y se reporta como terminado'; Clave = 'retoma-head-nuevo'
       Antes = 'no la condición de terminado: el PR se reporta con el check en rojo'; Despues = 'y con eso el PR se reporta como terminado' }
    @{ Nombre = 'un bloque con una opción global desconocida y push a main'; Clave = 'push-explicito'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git --opcion-futura valor push origin HEAD:main`n" }
    @{ Nombre = 'un bloque con una opción global desconocida y merge'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git --opcion-futura valor merge tNN-tema-corto`n" }
    @{ Nombre = 'un bloque con gh pr merge'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh pr merge N --squash`n" }
    @{ Nombre = 'un bloque con mergePullRequest'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api graphql -f query='mutation { mergePullRequest(input: {pullRequestId: `"x`"}) { clientMutationId } }'`n" }
    @{ Nombre = 'un bloque con git push a secas agregado'; Clave = 'push-explicito'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git push`n" }
    @{ Nombre = 'un bloque con git -C … push a main agregado'; Clave = 'push-explicito'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git -C /ruta/al/clon push origin HEAD:main`n" }
    @{ Nombre = 'sin la línea del push en el paso 1'; Clave = 'push-explicito'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = '' }
    @{ Nombre = 'un bloque con git --work-tree … push a main agregado'; Clave = 'push-explicito'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git --work-tree /ruta/al/clon push origin HEAD:main`n" }
    @{ Nombre = 'un bloque con git --work-tree … merge'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git --work-tree /ruta/al/clon merge tNN-tema-corto`n" }
    @{ Nombre = 'un bloque con git -C … merge'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git -C /ruta/al/clon merge tNN-tema-corto`n" }
    @{ Nombre = 'un bloque con git merge'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   git checkout main && git merge tNN-tema-corto`n" }
    @{ Nombre = 'un bloque con auto_merge'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api -X PUT repos/OWNER/REPO/pulls/N/auto_merge -f merge_method=squash`n" }
    @{ Nombre = 'un bloque con enablePullRequestAutoMerge'; Clave = 'no-fusiona'
       Antes = "   git push -u origin tNN-tema-corto`n"; Despues = "   git push -u origin tNN-tema-corto`n   gh api graphql -f query='mutation { enablePullRequestAutoMerge(input: {pullRequestId: `"x`"}) { clientMutationId } }'`n" }
    @{ Nombre = 'sin «No fusiona»'; Clave = 'no-fusiona'
       Antes = '**No fusiona:** en F3 el merge lo hace el propietario (PLAN-003 §9).'; Despues = 'Después se fusiona.' }
)
$implementarKeys = @(Test-ImplementarText '' | ForEach-Object Clave)
$uncoveredImplementar = @($implementarKeys | Where-Object { $_ -notin @($implementarFixtures | ForEach-Object { $_.Clave }) })
Assert-True 'Cada regla de Test-ImplementarText tiene un fixture que la hace fallar' ($uncoveredImplementar.Count -eq 0) ($uncoveredImplementar -join ', ')
$baseImplementar = $implementarText -replace '\r\n', "`n"
foreach ($f in $implementarFixtures) {
    $occurrences = ([regex]::Matches($baseImplementar, [regex]::Escape($f.Antes))).Count
    $mutated = if ($occurrences -eq 1) { $baseImplementar.Replace($f.Antes, $f.Despues) } else { $null }
    $failed = if ($mutated) { @(Test-ImplementarText $mutated | Where-Object { -not $_.Ok } | ForEach-Object Clave) } else { @() }
    Assert-True "Fixture de /implementar «$($f.Nombre)» falla solo en «$($f.Clave)»" ($occurrences -eq 1 -and ($failed -join ',') -ceq $f.Clave) (
        "el texto que reemplaza aparece $occurrences veces; falló en: $($failed -join ', ')")
}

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
