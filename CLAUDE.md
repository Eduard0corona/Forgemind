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
- R2, `pre-commit`, `pre-merge-commit` y `pre-applypatch`: ningún commit con archivos de secretos (`.env`, `.dpapi`, `.pfx`, claves) ni con contenido que parezca un token o una clave privada. Revisa el índice en `git commit`, en el commit de un `git merge` (también el de un `git pull` que hace merge) y en cada parche de `git am`.

**Guarda de Claude Code (`.claude/hooks/guard.ps1`).** `.claude/settings.json` la ejecuta antes de cada comando de shell y de cada edición de archivos. Bloquea:

- RH: commit, push, `am`, `merge` o `pull` con los hooks de git inactivos, en el repositorio de la sesión, en el de `git -C` o en el de un `cd` al inicio del comando (si esa ruta no se puede resolver, por estar en una variable, ser de red o no existir, se bloquea); `--no-verify` (también sus prefijos, como `am --no-v`), `commit -n`, `am -n`, cambios a `core.hooksPath` (leerlo con `git config --get` sí se permite) y configuración de git por variables de entorno.
- R3: `gh pr merge --admin`, `gh repo edit`, `gh secret`, `gh variable`, `gh repo deploy-key`, `gh workflow disable` y escrituras por `gh api` a la configuración y los permisos del repositorio (incluidos Actions, deploy keys y equipos), rulesets, protección de rama, statuses, check runs, colaboradores, webhooks, refs, merges y contenido en `main`, también por las mutaciones de GraphQL equivalentes (por ejemplo, `createCommitOnBranch`, `mergeBranch`, `updateRef`, `createRef` y `deleteRef`).
- R4: edición de rutas protegidas (workflows, `.claude/`, `.githooks/`, `CLAUDE.md`, `.mcp.json`, `CODEOWNERS` y la configuración de la revisión: `.github/claude-review.json`, `.github/scripts/` y los documentos de reglas que esa configuración lista; si existe y no se puede leer, se bloquea, y en una ruta de red, que no se lee, se bloquea cualquier archivo con extensión de documento), solo en proyectos de la fábrica, es decir, con `.claude/fabrica.json` y `"proyectoFabrica": true`. Este repositorio no lo tiene. Si no se puede saber de qué proyecto es el destino (git no puede leer el repositorio, o el marcador está vacío, no es JSON o `proyectoFabrica` no es booleano), cuenta como de la fábrica. Fuera de un repositorio, el marcador se busca en las carpetas padre. El proyecto se decide por el repositorio del archivo destino, no por el directorio de la sesión: en `Edit` y `Write`, por la ruta del archivo; en un comando, por el directorio de la sesión, por las rutas de `git -C`, `--work-tree`, `--git-dir` y `cd` (también `/c/...` de Git Bash, y encadenadas, como `cd .. && cd otro-clon` o `git -C .. -C otro-clon`; un `cd` sin argumento cuenta como el home, y también `env -C`), por las rutas absolutas (también entre comillas y con espacios) y por las relativas que nombran una ruta protegida (`../otro-clon/.github/workflows/ci.yml`). Basta con que una sea de la fábrica, así que una sesión en ForgeMind tampoco puede escribir un workflow en otro clon de la fábrica. Con la sesión en un proyecto de la fábrica, `Edit` y `Write` también se bloquean en una ruta protegida de otro repositorio o fuera de uno, como `~/.claude/settings.json`. Las URL no cuentan como rutas, y una ruta UNC (`//servidor/recurso`, también de WebDAV) o `~usuario/…` cuentan como de la fábrica sin consultarlas. Un comando cuenta como escritura si usa una forma conocida (redirección, `cp`, `mv`, `rm`, `sed -i`, `tee`, `git rm|mv|checkout|restore|apply`, los cmdlets de escritura de PowerShell y sus alias en posición de comando, `[IO.File]::Write…`, un intérprete como `python` o `pwsh`); una forma que no está en la lista no se detecta, y para eso está la barrera de GitHub (ruleset y `CODEOWNERS`).

La guarda lee el texto del comando: detecta los errores y atajos comunes, pero no evasiones deliberadas, ni lo que lanza un script, ni rutas armadas en variables. Por eso R1 y R2 viven en git y no en la guarda. Las dos capas son una segunda barrera; la primera es GitHub (ruleset, `CODEOWNERS` e identidad de la fábrica sin *bypass*, PLAN-003 §5). Solo se ignora el cuerpo de un heredoc con la etiqueta entre comillas que `cat` o `tee` escriben a un archivo.

Hay dos límites conocidos, y los cubre la barrera de GitHub:
- R2 no corre en `cherry-pick`, `revert` ni `rebase` (tampoco en un `pull --rebase`). Tampoco en un merge *fast-forward*, que no crea commit.
- En una rama o un worktree sin `.githooks/`, git no corre los hooks aunque `core.hooksPath` siga apuntando a `.githooks`.

Si una guarda bloquea algo legítimo, se le avisa al propietario; no se busca la forma de rodearla.

## Secretos

- Nunca se escriben, se muestran ni se suben valores de tokens, claves o contraseñas.
- El token del Worker vive solo en DPAPI en la PC del propietario (ADR-001). Claude no lo lee ni lo descifra.
- Los pasos con credenciales (`setup-token`, guardar el token) los hace el propietario.
