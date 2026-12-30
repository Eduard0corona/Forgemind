# ForgeMind · instrucciones para Claude Code

Este repositorio es la base de una software factory con agentes sobre Claude Code. El plan vigente es [PLAN-003](docs/PLAN-003-Fabrica-con-agentes.md). La entrega A (API, Worker y web) está congelada: la CI la sigue probando, pero no se le agregan funciones. La entrega B ([PLAN-002](docs/PLAN-002-Entrega-B.md)) está en pausa.

## Idioma y estilo

- Documentación, commits, PRs y comentarios en español de México.
- Código y nombres técnicos en inglés cuando ya siguen esa convención en el archivo.
- Fechas absolutas en los documentos (por ejemplo, 26 de diciembre de 2026), nunca «ayer» o «la semana pasada».

## Flujo de trabajo

Se sigue [CONTRIBUTING.md](CONTRIBUTING.md). En resumen:

1. Una rama por tarea a partir de `main`; nunca se trabaja ni se empuja directo a `main`.
2. TDD: primero la prueba que falla, luego el código, y se registra en el PR el fallo y el resultado.
3. El PR se abre en borrador con la plantilla `.github/pull_request_template.md` y se marca como listo cuando la CI está en verde.
4. La revisión automática (`claude-code-review`) cuenta como revisión independiente cuando corre completa.
5. En este repositorio **el merge lo hace el propietario**, siempre con su autorización explícita y sobre el commit revisado. No se activa *auto-merge*. El merge automático de PLAN-003 §5 aplica solo a los proyectos que construye la fábrica.

## Comandos

- .NET 10: `dotnet test ForgeMind.slnx -m:1`
- Web (`factory-web`, Node 24): `npm ci` y `npm test` después de `dotnet build ForgeMind.slnx -c Release`
- Specs y planes de la fábrica (PowerShell 7): `pwsh -NoProfile -File tests/specs/specs.Tests.ps1` (requiere .NET 10) y `pwsh -NoProfile -File tests/plans/plans.Tests.ps1`
- Revisión automática por proyecto (PowerShell 7, bash y jq): `pwsh -NoProfile -File tests/review/review.Tests.ps1` y `pwsh -NoProfile -File tests/review/protected.Tests.ps1`
- Ruleset y CODEOWNERS (PowerShell 7): `pwsh -NoProfile -File tests/ruleset/ruleset.Tests.ps1`
- Guardas de la fábrica (PowerShell 7): `pwsh -NoProfile -File tests/hooks/guard.Tests.ps1` y `pwsh -NoProfile -File tests/hooks/githooks.Tests.ps1`

## Guardas (hooks)

Hay dos capas en la máquina, y las dos fallan cerrado: requieren `pwsh` (PowerShell 7) en el `PATH`.

**Hooks de git (`.githooks`).** Se activan una vez por clon con `git config core.hooksPath .githooks`. Revisan lo que git de verdad confirma o empuja, así que no dependen de cómo se escriba el comando:

- R1, `pre-push`: ningún push a `main` o `master`, ni por `HEAD`, comodines, `--all` o cualquier otra forma.
- R2, `pre-commit`: ningún commit con archivos de secretos (`.env`, `.dpapi`, `.pfx`, claves) ni con contenido que parezca un token o una clave privada. `pre-merge-commit` y `pre-applypatch` aplican la misma revisión al commit de `git merge` y a cada parche de `git am`.

**Guarda de Claude Code (`.claude/hooks/guard.ps1`).** `.claude/settings.json` la ejecuta antes de cada comando de shell y de cada edición de archivos. Bloquea:

- RH: commit, push, `am`, `merge` o `pull` con los hooks de git inactivos en el repositorio donde corren. Ese repositorio se toma de `git -C <ruta>` y de un `cd <ruta> &&` al inicio; si la ruta no se puede resolver, se bloquea. Un `cd` (o `chdir`, `pushd`, `Set-Location`…) en cualquier otra posición también se bloquea, sea cual sea la palabra que lo antecede (`if`, `case`, `command`, una asignación…), igual que `\cd` o `"cd"` en bash, un `cd` con la salida redirigida pegada (`cd>/dev/null`) y el `cd..` o `cd\` de PowerShell. También bloquea `--no-verify`, `commit -n`, cambios a `core.hooksPath` y configuración de git por variables de entorno.
- R3: `gh pr merge --admin`, `gh repo edit`, `gh secret`, `gh variable`, `gh repo deploy-key`, `gh workflow disable` y escrituras por `gh api` a la configuración y los permisos del repositorio (incluidos Actions, deploy keys y equipos), rulesets, protección de rama, statuses, check runs, colaboradores, webhooks, refs, merges y contenido en `main`, también por las mutaciones de GraphQL equivalentes (por ejemplo, `createCommitOnBranch`, `mergeBranch`, `updateRef`, `createRef` y `deleteRef`).
- R4: edición de rutas protegidas (workflows, `.claude/`, `.githooks/`, `CLAUDE.md`, `.mcp.json`, `CODEOWNERS`), solo en proyectos de la fábrica, es decir, con `.claude/fabrica.json` y `"proyectoFabrica": true`. Este repositorio no lo tiene.

La guarda lee el texto del comando: detecta los errores y atajos comunes, pero no evasiones deliberadas, ni lo que lanza un script, ni rutas armadas en variables. Por eso R1 y R2 viven en git y no en la guarda. Las dos capas son una segunda barrera; la primera es GitHub (ruleset, `CODEOWNERS` e identidad de la fábrica sin *bypass*, PLAN-003 §5). Solo se ignoran el cuerpo de un heredoc con la etiqueta entre comillas que `cat` o `tee` escriben a un archivo y el texto de un mensaje de git o gh: `-m`, `-am`, `--body` y similares entre comillas (las dobles, solo sin `$(…)`; en bash, tampoco con un `$` que no sea una variable simple, como `${x@P}`), también `"$(cat <<'EOF' … EOF)"`. El mensaje solo se ignora si es una opción de `git commit`, `tag`, `merge`, `stash` o `notes`, o de `gh pr`, `issue` o `release` (con `git submodule foreach`, `git bisect run` o `bash -c -m "…"` la cadena se ejecuta). Si no se puede saber con certeza dónde termina el mensaje, no se ignora: el mensaje solo se ignora si el texto de antes, incluidos los mensajes anteriores, tiene solo letras, dígitos, espacios, variables simples (`$x`) y `. , : / = + @ % ; & | ' " ( ) { } < > - \`, y si en él no hay comillas tipográficas (PowerShell) ni `$'…'` o una comilla escapada (bash). Tampoco con una `\` antes de una comilla o de un metacarácter, una llave, un heredoc cuyo cuerpo sigue en el comando, una redirección `>&`, `&>` o `>|`, o un fin de línea CRLF (bash), ni con `--%` o un here-string (PowerShell). Falso positivo conocido: un `#` u otro carácter fuera de la lista en un mensaje anterior (como `(#25)` en el título) deja sin ignorar los mensajes siguientes, y un `cd` mencionado en ellos bloquea; el cuerpo puede ir en otro comando o en un `-m` sin `#` antes. El here-string de PowerShell (`@'…'@`) y el heredoc de `git commit -F -` no se ignoran: un `cd` mencionado en ellos bloquea, aunque sea solo texto (falso positivo conocido; el mensaje puede ir en `-m "…"`).

Hay dos límites conocidos, y los cubre la barrera de GitHub:
- R2 corre en `git commit`, en el commit de `git merge` y en `git am`, pero no en `cherry-pick`, `rebase` ni en un merge *fast-forward* (que no crea commit).
- En una rama o un worktree sin `.githooks/`, git no corre los hooks aunque `core.hooksPath` siga apuntando a `.githooks`.

Si una guarda bloquea algo legítimo, se le avisa al propietario; no se busca la forma de rodearla.

## Secretos

- Nunca se escriben, se muestran ni se suben valores de tokens, claves o contraseñas.
- El token del Worker vive solo en DPAPI en la PC del propietario (ADR-001). Claude no lo lee ni lo descifra.
- Los pasos con credenciales (`setup-token`, guardar el token) los hace el propietario.
