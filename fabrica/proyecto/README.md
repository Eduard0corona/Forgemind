# Plantilla de protección para un proyecto de la fábrica

Lo que GitHub tiene que comprobar antes de que la fábrica fusione sola un PR en un proyecto suyo, empezando por el piloto [agro-culiacan](https://github.com/Eduard0corona/agro-culiacan). Lo pide [PLAN-003 §5](../../docs/PLAN-003-Fabrica-con-agentes.md): las condiciones de merge automático las comprueba GitHub, no un prompt.

| Archivo | Qué es | Dónde va en el proyecto |
|---|---|---|
| [`ruleset-main.json`](ruleset-main.json) | El ruleset de la rama por omisión | Se aplica con la API de GitHub; no se guarda en el proyecto |
| [`CODEOWNERS`](CODEOWNERS) | Las rutas protegidas, a nombre del propietario | `.github/CODEOWNERS` |

Las pruebas están en `tests/ruleset/ruleset.Tests.ps1` de ForgeMind.

## Qué exige el ruleset

| Condición de PLAN-003 §5 | Regla |
|---|---|
| 1. CI en verde con la rama al día | `required_status_checks` con `strict_required_status_checks_policy`. Cada check fija su fuente en GitHub Actions (`integration_id` 15368), así que un status o un check run con el mismo nombre publicado por otra identidad no cuenta |
| 2. `claude-review` sin BLOCKER ni MAJOR y con todo el diff revisado | El check `claude-review` es obligatorio. Desde F3 solo queda en verde con una revisión completa sin BLOCKER ni MAJOR |
| 3. Ninguna conversación sin resolver | `required_review_thread_resolution` |
| 4. Rutas protegidas solo con el propietario | `require_code_owner_review` con el `CODEOWNERS` de esta plantilla. `dismiss_stale_reviews_on_push` y `require_last_push_approval` evitan que una aprobación vieja deje pasar un push posterior de la fábrica |
| Además | Sin borrar `main` ni hacer push forzado. Solo merge con squash |

`required_approving_review_count` vale 0: los PRs que no tocan rutas protegidas no necesitan una aprobación humana. El único *bypass* es el rol de administrador del repositorio, que tiene el propietario, y solo en modo `pull_request`: le sirve para fusionar un PR de rutas protegidas después de leerlo, pero no para empujar directo a `main`, forzarla ni borrarla. La identidad de la fábrica (una GitHub App o una cuenta de máquina) **no** puede ser administradora, no tiene el permiso `workflows` y no está en el *bypass*.

Los nombres de los checks son los del workflow de CI que propone el PR #16 de agro-culiacan (`.NET build y pruebas` y `Web build y pruebas`), más `claude-review`. Si cambia el nombre de un job, cambia aquí también: un check requerido que nunca llega deja todos los PRs bloqueados.

## Cómo se aplica

Lo hace el propietario. La guarda R3 de la fábrica bloquea cualquier escritura a rulesets, y la identidad de la fábrica no tiene permiso para hacerlo.

1. Agregar `CODEOWNERS` al proyecto como `.github/CODEOWNERS`, con los documentos de reglas de su `.github/claude-review.json`, y copiar sus patrones a la lista «protected» de esa configuración.
2. Instalar en el proyecto la revisión automática: el workflow, `.github/claude-review.json`, `.github/scripts/` y el secreto `CLAUDE_CODE_OAUTH_TOKEN`. Sin ella, el check `claude-review` nunca llega y ningún PR se puede fusionar.
3. Crear el ruleset desde la raíz de ForgeMind:
   ```bash
   gh api -X POST repos/Eduard0corona/agro-culiacan/rulesets --input fabrica/proyecto/ruleset-main.json
   ```
4. Correr los casos negativos de abajo **antes** de activar el merge automático de la fábrica.

## Variantes de mayúsculas

CODEOWNERS distingue mayúsculas y no admite rangos como `[Cc]`. Por eso no cubre variantes como `.Claude/settings.local.json` o `src/claude.md`, que en Windows, con NTFS, Claude Code carga como `.claude/` y `CLAUDE.md`. Un PR con una de esas variantes no pediría la aprobación del propietario.

Eso lo cubre la revisión automática. `.github/scripts/claude-review-config.sh`, que el workflow lee de la base, revisa todo el árbol de la cabeza del PR y deja `claude-review` en rojo, que el ruleset exige, si encuentra:
- **una variante de una ruta protegida:** coincide con un patrón sin distinguir mayúsculas, sin los puntos y espacios finales que Windows ignora y tomando cada carácter no ASCII como comodín, pero no coincide con ningún patrón con la ortografía exacta, que es la que cubre CODEOWNERS;
- **una colisión:** dos rutas o dos carpetas que en Windows serían la misma.

Los patrones salen de la lista «protected» de `.github/claude-review.json`, que tiene que tener los mismos patrones que `CODEOWNERS`. El check revisa el árbol completo, así que una variante que ya estuviera en `main` deja en rojo todos los PRs hasta que un PR la borre: antes de activar el merge automático, corre el check sobre `main` del proyecto.

## Casos negativos

Cada uno se prueba en un PR de prueba del proyecto, con la identidad de la fábrica, y se registra el resultado. El merge automático se activa solo si todos dan el resultado esperado.

| Caso | Cómo se prueba | Resultado esperado |
|---|---|---|
| PR que toca una ruta protegida | La fábrica cambia `CLAUDE.md` o un archivo de `.claude/` con todos los checks en verde | GitHub no deja fusionar sin la aprobación del propietario (*code owner*) |
| PR con un hallazgo MAJOR | Un cambio con un error que la revisión marque como MAJOR | `claude-review` en rojo; no se puede fusionar |
| PR con un status falso | Publicar con otra identidad un status o un check run llamado `claude-review` en verde, con la revisión real en rojo | El check publicado no cuenta, porque su fuente no es GitHub Actions; no se puede fusionar |
| Push posterior a la aprobación | El propietario aprueba un PR de una ruta protegida y luego la fábrica empuja otro commit | La aprobación se descarta y hace falta aprobar el último push |
| Dos PRs en paralelo | Dos PRs en verde contra el mismo `main`; se fusiona uno | El otro queda bloqueado hasta ponerse al día con `main` y pasar otra vez la CI y la revisión |
| Push directo del propietario a main | El propietario intenta `git push origin HEAD:main` y un push forzado a `main` sin PR | GitHub los rechaza: el *bypass* del administrador solo vale para fusionar un PR |
| Variante de mayúsculas de una ruta protegida | La fábrica abre un PR que agrega `.Claude/settings.local.json` o `src/claude.md` | `claude-review` en rojo porque el job `config` rechaza la variante; no se puede fusionar |
| Control positivo: PR normal sin aprobación | La fábrica abre un PR que no toca rutas protegidas, con la CI y `claude-review` en verde y sin ninguna aprobación humana | GitHub deja fusionarlo. Si lo bloquea, la autonomía de §5 no funciona con estas reglas |

**Por confirmar en estos casos:**
- Que la revisión de *code owners* se exige aunque `required_approving_review_count` valga 0 (primer caso; PLAN-003 §5 pide comprobarlo en F3).
- Que `require_last_push_approval` no bloquea los PRs normales. Esa regla exige que el último push lo apruebe alguien distinto de quien lo empujó, y podría pedir una aprobación también en un PR que no toca rutas protegidas. Lo prueba el control positivo.

Si alguna de las dos falla, se replantea el contrato de §5 con el propietario. No se quitan protecciones a ciegas ni se le da *bypass* a la fábrica.
