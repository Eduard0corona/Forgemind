# Software Factory · PLAN-003 · Fábrica con agentes sobre Claude Code

**Estado: BORRADOR, con las preguntas Q1, Q3, Q4 y Q5 respondidas por el propietario el 26-dic-2026.** Este documento no autoriza implementación, gasto ni cambios de facturación. Reorienta el proyecto y deja en pausa [[PLAN-002-Entrega-B]]. La línea base de producto sigue siendo [[SPEC-001-v0.2]] para lo ya construido en la entrega A.

Fecha: 26 de diciembre de 2026, sobre `main` `4225cc6`. Fuentes oficiales consultadas el mismo día (§12).

## 1. Decisión y contexto

Al revisar la finalidad de B00, el propietario aclaró el objetivo del proyecto:

> Una software factory donde todo el proceso lo haga una IA a la cual se le pase una idea, pueda hacer preguntas y después, con nuestras skills o comandos, genere specs, planes, tasking, implementaciones, bug fixing, testing y deploy, todo automático.

La entrega B (PLAN-002) no lleva ahí. Su Worker invoca Claude Code **sin herramientas, sin MCP y con un solo turno** para producir un documento de análisis. Esa restricción es correcta para un análisis seguro, pero una fábrica necesita lo contrario: leer y escribir código, correr pruebas, abrir PRs y desplegar.

**Decisión del propietario (26-dic-2026):**

1. Se **pausan** B00, B02 a B07 y BH de PLAN-002; BH es la tarea que habilitaba el proveedor real, y no se habilita. B01 queda como evidencia válida del comportamiento del CLI 2.1.355 en Windows. Los criterios de B00 ya registrados (PR #21) se conservan por si se retoma.
2. La fábrica se construye **sobre Claude Code**, con skills, subagentes, hooks y GitHub como estado. No se escribe un orquestador propio mientras Claude Code cubra la fase.
3. Lo construido en la entrega A (la API, el Worker, la web, la plantilla de discovery, el validador y el formato de criterios) se conserva en `main` y se reutiliza donde sirva (§6).

## 2. Objetivo y alcance

**Objetivo:** que una idea escrita en lenguaje natural llegue a software desplegado con la menor intervención humana posible, pasando por estas fases:

| # | Fase | Entrada | Salida |
|---|---|---|---|
| 1 | Discovery | Idea en texto | Preguntas y, con las respuestas, una spec con criterios de aceptación |
| 2 | Plan | Spec validada | Plan técnico con decisiones, riesgos y alternativas |
| 3 | Tasking | Plan completo | Tareas pequeñas como issues de GitHub, con dependencias y criterios |
| 4 | Implementación | Una tarea | Rama, pruebas primero (TDD), código y PR en borrador |
| 5 | Revisión y corrección | PR | Revisión automática y correcciones hasta CI en verde y sin hallazgos bloqueantes |
| 6 | Bug fixing | Issue de bug o CI roja en `main` | Prueba que reproduce, corrección y PR |
| 7 | Deploy | `main` en verde | Despliegue al entorno, con verificación posterior |

**Fuera de alcance de este plan:** ofrecer la fábrica a terceros, cobrarla, ejecutarla para clientes o con datos laborales confidenciales. Cada una exige revisar términos y facturación (§8).

## 3. Principios

1. **Claude Code es el motor.** Cada fase es una skill (`.claude/skills/<nombre>/SKILL.md`) que Claude invoca por descripción o con `/<nombre>`. Las tareas aisladas usan subagentes (`.claude/agents/`) con herramientas y modelo restringidos.
2. **GitHub es el estado.** Specs y planes viven en `docs/`, las tareas son issues, el trabajo son PRs, y la verdad sobre calidad es la CI. Nada de estado propio en una base de datos mientras GitHub alcance.
3. **Una puerta humana, el despliegue a producción** (§5). Fuera de ella, la fábrica avanza sola dentro de condiciones que comprueba GitHub, no un prompt.
4. **Las reglas duras van en hooks, no en prompts.** Un hook `PreToolUse` puede negar una acción (código de salida 2 o `permissionDecision: "deny"`). Las instrucciones en texto se pueden ignorar; un hook no.
5. **Lo probado se reutiliza.** La plantilla de discovery, `validar.cs`, el formato `AC-001 Dado … Cuando … Entonces …`, la plantilla de PR y la revisión automática de CI ya existen y funcionan.
6. **Cada fase deja evidencia revisable**: un documento, un issue, un PR o un log de CI. Si una fase no deja rastro, no se puede auditar ni repetir.

## 4. Arquitectura

```
Idea ──► /discovery (pregunta al propietario) ──► spec (docs/specs/) ──► /plan ──► plan (docs/plans/)
     ──► /tasking ──► issues ──► /implementar (por issue, en worktree)
     ──► PR borrador ──► CI ──► /corregir-ci hasta verde ──► listo para revisión
     ──► claude-code-review ──► /corregir-ci hasta sin hallazgos bloqueantes
     ──► merge automático (§5) ──► main ──► /deploy ──► [Puerta: producción] ──► verificación
```

| Pieza | Qué es | Dónde |
|---|---|---|
| Skills de fase | Una por fase, con su plantilla y su criterio de terminado | `.claude/skills/` |
| Subagentes | Implementador TDD, revisor, investigador; cada uno con herramientas limitadas | `.claude/agents/` |
| Hooks | Guardas: no push a `main`, no secretos en commits, no deploy sin aprobación, no cambios a rutas protegidas sin el propietario | `.claude/settings.json` |
| Orquestación | Una skill `/fabrica` que encadena fases; para muchas tareas en paralelo, workflows o subagentes en worktrees | `.claude/skills/fabrica/` |
| CI | La que ya existe (build, pruebas, React y `claude-code-review`) | `.github/workflows/` |
| Deploy | Skill `/deploy` que despliega en la PC del propietario (por ejemplo, Docker Compose) solo después de su aprobación explícita | `.claude/skills/deploy/` |

Claude Code ya ofrece lo necesario para la orquestación:
- **Subagentes en segundo plano**, que corren en paralelo.
- **Worktrees** (`claude --worktree`, o `isolation: worktree` en un subagente), que dan a cada tarea su propia copia del repositorio.
- **Workflows dinámicos**: scripts que coordinan hasta 16 agentes concurrentes por omisión.

No hace falta construir un orquestador.

## 5. Puertas humanas

**Decisión del propietario (Q1, 26-dic-2026): una sola puerta, el despliegue a producción.** Spec, plan y merge avanzan sin aprobación. El propietario sigue participando en dos puntos que no son puertas: responde las preguntas de `/discovery`, porque solo él tiene esa información, y puede detener la fábrica en cualquier momento.

| Punto | Quién decide | Condición |
|---|---|---|
| Spec | La fábrica | `validar.cs` en OK y todas las preguntas de discovery respondidas. La spec queda en `docs/specs/` para que el propietario la lea cuando quiera |
| Plan | La fábrica | Estructura completa (decisiones, riesgos, alternativas) y trazabilidad a los criterios `AC-` de la spec |
| Merge | La fábrica, de forma automática | Las cuatro condiciones de merge automático de abajo |
| **Producción** | **El propietario** | Aprueba de forma explícita cada despliegue. Es efecto externo e irreversible |

**Condiciones de merge automático.** Todas tienen que cumplirse; las comprueba GitHub (protección de rama o *ruleset* con *auto-merge*), no un prompt:
1. CI completa en verde para el último commit, **con la rama al día con `main`** (checks estrictos, *require branches to be up to date*) o a través de una *merge queue* con la CI y `claude-review` corriendo también en `merge_group`; si no, dos PRs en verde contra el mismo `main` viejo pueden fusionarse solos y dejar `main` en rojo. Los checks requeridos del ruleset fijan su fuente (*expected source*: GitHub Actions), para que un *commit status* o un *check run* con el mismo nombre publicado por otra identidad no cuente; esto aplica también a la condición 2.
2. `claude-code-review` con 0 BLOCKER y 0 MAJOR para ese mismo commit, y con todo el diff revisado. **Hoy el check no lo garantiza:** solo falla con BLOCKER o con la revisión incompleta, y deja en verde un PR que cambia el propio workflow (área `not-run`). §6 agrega ese cambio; hasta entonces no hay merge automático. Un check omitido cuenta como aprobado en GitHub, y hoy `claude-review` se omite en los PRs de Dependabot y de forks; por eso esos PRs no tienen merge automático: el cambio (4) de §6 hace que el check termine en rojo, no omitido, cuando no hubo revisión real.
3. Ningún hilo de revisión sin resolver (regla *require conversation resolution* del ruleset). GitHub deja que cualquiera con escritura resuelva un hilo, así que la fábrica solo resuelve hilos abiertos por su propia identidad o por la revisión automática, y solo después de responder qué cambió; un hook lo comprueba (§7). Los hilos del propietario los resuelve él.
4. El PR no toca rutas protegidas: `.github/workflows/`, todo `.claude/` (settings, hooks, agents, skills), `.githooks/`, `CLAUDE.md`, `.mcp.json`, la configuración de la revisión ni el propio `CODEOWNERS`. Todo lo que la revisión automática carga desde la cabeza del PR está protegido, porque con ello un PR podría dirigir a su propio revisor (si no, un primer PR podría quitar sus entradas y un segundo cambiar las guardas sin el propietario). Un PR que las toca necesita merge del propietario, porque con ellas la fábrica podría desactivar sus propias guardas. **Mecanismo:** un archivo `CODEOWNERS` asigna esas rutas al propietario y un *ruleset* de `main` exige la revisión de *code owners*, descarta las aprobaciones al haber un push nuevo (*dismiss stale reviews on push*) y exige que el último push lo apruebe alguien distinto de quien lo empujó (*require approval of the most recent push*); así una aprobación vieja no deja pasar un commit posterior de la fábrica. Así, un PR que toca esas rutas necesita la aprobación del propietario y los demás no. Se confirma en F3 que el ruleset se comporta así con cero aprobaciones generales.

**Alcance.** El merge automático aplica a los proyectos que construye la fábrica, empezando por el piloto. Los cambios a la fábrica misma (este repositorio, sus skills y hooks) siguen con merge del propietario, como hasta ahora.

**Identidad de la fábrica.** Las condiciones solo funcionan si la fábrica actúa en GitHub con una identidad propia, distinta de la del propietario: una GitHub App o una cuenta de máquina, con permisos de escritura sobre el contenido y los PRs del repositorio pero **sin rol de administrador, sin el permiso `workflows` y fuera de la lista de *bypass*** del ruleset. Sin el permiso `workflows`, GitHub rechaza cualquier push de la fábrica que cree o cambie archivos en `.github/workflows/`, en cualquier rama, con o sin PR; así no puede correr un workflow propio que publique un check falso atribuido a GitHub Actions ni lea los secretos del repositorio. Con las credenciales del propietario, la fábrica podría fusionar con `--admin`, saltarse la revisión de *code owners* o borrar el ruleset. Además, el propietario no puede aprobar su propio PR, así que un PR de rutas protegidas firmado con su identidad solo entraría con *bypass*. Los hooks de §7 niegan además esas acciones como segunda barrera.

**La configuración exacta del ruleset** (reglas, checks requeridos y su fuente, *code owners*, *bypass*) se escribe como archivo versionado en F3 y se prueba con casos negativos antes de activar el merge automático: un PR que toca una ruta protegida, uno con MAJOR, uno con un status falso uno con un push posterior a la aprobación y dos PRs en paralelo que chocan entre sí.

**Riesgo aceptado.** Sin puerta en la spec, la fábrica puede construir algo equivocado con total confianza. Se mitiga con las preguntas de discovery, la trazabilidad spec → plan → tareas → pruebas y la puerta de producción; la decisión se revisa después del piloto.


## 6. Qué se reutiliza de ForgeMind

| Pieza existente | Uso en la fábrica |
|---|---|
| `docs/evidence/B00/plantilla-discovery-b00.md` | Base de la skill `/discovery`: once secciones, dictamen, hechos contra supuestos, no inventar datos |
| `docs/evidence/B00/validar.cs` y `MarkdownValidator` | Validación estructural de la spec antes de pasar al plan |
| Formato de criterios `AC-001 Dado … Cuando … Entonces …` | Formato obligatorio de criterios en specs y tareas |
| `.github/pull_request_template.md` | Plantilla de PR de `/implementar` |
| `claude-code-review.yml` | Base de la revisión automática de la fase 5, **con cuatro cambios**: (1) hoy no revisa borradores y deja el check en rojo a propósito, así que `/implementar` abre el PR en borrador, espera la CI en verde y entonces lo marca como listo; eso no es una puerta humana: el merge lo deciden después las condiciones de merge automático (§5); (2) su matriz de áreas y su prompt son de ForgeMind (rutas `src/ForgeMind.*`, SPEC-001, PLAN-001), así que se parametriza por proyecto: áreas y documentos de reglas en un archivo de configuración del repositorio. (3) el check `claude-review` también falla con MAJOR > 0 y con cualquier área `not-run`, para que la condición 2 de merge automático la compruebe GitHub. (un PR que cambia el propio workflow siempre queda `not-run`, porque la revisión corre la versión de `main`; esos PRs son de rutas protegidas y los fusiona el propietario con *bypass*, después de leerlos, igual que hoy en este repositorio. El propietario es la única identidad en la lista de *bypass*); (4) en los PRs de Dependabot y de forks el check termina en rojo en vez de omitirse, para que no cuenten como revisados. Se hace en F3 |
| PLAN-001 y PLAN-002 | Ejemplos de la estructura que debe producir `/plan` |
| API, Worker y web de A | Se quedan congeladas en `main`. Si más adelante hace falta un tablero de la fábrica, la web de A es candidata; no forma parte de este plan |

**Diferencia con la plantilla de B00:** en B00 el modelo responde en un solo turno, así que sus preguntas solo pueden quedar escritas en «Preguntas abiertas». En la fábrica, `/discovery` **sí conversa**: hace las preguntas, espera las respuestas del propietario y luego escribe la spec con ellas.

## 7. Seguridad

- **Hooks de guarda**:
  - No hay `git push` a `main`.
  - No hay commits con archivos de secretos (`.env`, `*.dpapi`, credenciales).
  - **Puerta de producción.** Ningún despliegue sin aprobación del propietario, por cualquier vía. La barrera es **estructural, no un hook**: las sesiones de la fábrica corren sin acceso al motor de contenedores ni al entorno de despliegue (por ejemplo, con un usuario de Windows o una distribución de WSL sin acceso a Docker), así que ni un comando directo ni un script de pruebas que llame a `docker compose` puede desplegar. `/deploy` lo ejecuta el propietario en su propio entorno, después de aprobar. Las reglas `ask` y un `PreToolUse` sobre los comandos de despliegue conocidos son solo una segunda barrera: leen el texto del comando y no ven lo que lanza un script. F5 lo prueba con dos casos negativos: un `docker compose up` directo y una prueba que intenta levantar un contenedor; ambos tienen que fallar por falta de acceso, no por el hook.
  - No se publican *commit statuses* ni *check runs* (`gh api` a `statuses/` o `check-runs`).
  - No se usa `gh pr merge --admin`, ni se cambian rulesets, protección de rama, `CODEOWNERS`, colaboradores o permisos del repositorio.
  - No se editan las rutas protegidas de §5 (condición 4). Un `PreToolUse` sobre `Edit`, `Write` y `Bash` niega esas rutas en los proyectos que construye la fábrica; cuando el propietario pide un cambio ahí, lo hace en una sesión suya sin ese hook; como el PR queda a su nombre y GitHub no le deja aprobarlo, lo fusiona él con *bypass* después de leerlo (§6, cambio 3). La aprobación de *code owner* es la que frena los PRs de la fábrica, no los del propietario.
  - No se resuelven hilos de revisión abiertos por otra identidad que la fábrica o la revisión automática.
  - Los hooks corren en la máquina del propietario y son una segunda barrera: la primera es GitHub (ruleset, `CODEOWNERS` e identidad de la fábrica sin *bypass*). El push a `main` y los secretos los revisan hooks de git (`.githooks`), que ven lo que de verdad se empuja o se confirma; el hook de Claude Code lee el texto del comando y solo cuida que esos hooks estén activos y no se omitan.
  - No se borran ramas ajenas.
- **Hooks que fallan cerrados:** se configuran con `onFailure: "block"` cuando son una puerta. La documentación advierte que, sin eso, no se debe contar con un hook bloqueado como puerta.
- **Permisos por fase.** Discovery y plan solo necesitan `Bash` para git, para abrir el PR, para leer los PRs abiertos y sus archivos con `gh api`, solo GET (discovery lo necesita para elegir el siguiente número `SPEC-NNN`), y para validar el documento con `validar.cs` y las pruebas de specs. Esa validación no es inocua: `dotnet run` evalúa el MSBuild del repositorio, compila y ejecuta `ForgeMind.Application` y `ForgeMind.Domain` y restaura paquetes de NuGet con red. Permitirla equivale a permitir `dotnet run` sobre el código del repositorio, y así se configura en F6. El implementador sí, pero sin red salvo los registros de paquetes. Deploy es local (Q4): corre en la PC del propietario, no necesita credenciales de nube y se lanza solo con su aprobación.
- **Las condiciones de ADR-001** sobre el token (DPAPI, token dedicado, sin compartir) siguen vigentes para cualquier ejecución local con la suscripción.

## 8. Facturación y términos

Esta es la restricción principal, como en B.

| Modo | Cuándo aplica | Estado |
|---|---|---|
| **Supervisado con la suscripción** | El propietario abre una sesión de Claude Code, lanza la fábrica y la sigue mientras corre; las fases se encadenan dentro de esa sesión | Es lo más cercano al uso ordinario: la página legal no impide que «an end user» use «the unmodified Claude Code binary with their own Claude subscription». **No es un caso cubierto de forma explícita**: encadenar fases solas dentro de una sesión supervisada se parece más al uso de herramientas automáticas que a lanzar cada fase a mano. Riesgo aceptado mientras el propietario esté presente y la fábrica no corra fuera de su sesión |
| **GitHub Action con `CLAUDE_CODE_OAUTH_TOKEN`** | La revisión automática de CI, que ya corre | Documentado de forma explícita para la Action con planes Pro, Max, Ultra, Team y Enterprise |
| **Desatendido** (la fábrica corre sin una sesión abierta por el propietario: de noche, por eventos o programada) | F6 en adelante | La página legal pide API key a quien construye «products or services» con el Agent SDK y supone «ordinary, individual usage» en los límites de la suscripción. **Recomendación: API key de Console con tope de gasto**, o confirmar con Anthropic antes de usar la suscripción |

Hasta F5, la fábrica funciona en modo supervisado: el propietario lanza la fábrica en una sesión de Claude Code, la sigue mientras corre y aprueba el despliegue. Es más lento que «todo automático» y no está libre de ambigüedad (ver la fila de arriba), pero es el modo de menor riesgo con la suscripción. El salto a desatendido (F6) es una decisión de facturación aparte (Q2).

## 9. Incrementos

Cada incremento es un PR con evidencia y termina en algo usable.

| # | Incremento | Resultado usable | Puerta de salida |
|---|---|---|---|
| **F0** | Base: `CLAUDE.md` con convenciones, estructura `.claude/`, hooks de guarda | Los hooks de git de `.githooks` rechazan el push a `main` (R1, `pre-push`) y los commits con secretos (R2, `pre-commit`) sobre lo que git de verdad empuja o confirma. `.claude/hooks/guard.ps1` exige que esos hooks estén activos y no se omitan (RH), y bloquea `--admin` y las escrituras a la configuración, los checks y la rama principal del repositorio (R3) y, en proyectos de la fábrica, la edición de rutas protegidas (R4). `tests/hooks/githooks.Tests.ps1` prueba los hooks de git con commits y pushes reales, y `tests/hooks/guard.Tests.ps1` prueba la guarda; los dos corren en Linux y Windows. La guarda de despliegue se agrega en F5 | Hooks probados en CI |
| **F1** | `/discovery`: idea → preguntas → spec validada | Una spec de una idea real, con preguntas respondidas por el propietario y `validar.cs` en OK | `validar.cs` en OK y preguntas respondidas |
| **F2** | `/plan` y `/tasking`: spec → plan → issues | Plan e issues creados con criterios, dependencias y trazabilidad a la spec | Trazabilidad completa |
| **F3** | `/implementar`: issue → worktree → TDD → PR borrador → corregir CI → listo para revisión → corregir hallazgos. Incluye parametrizar `claude-code-review.yml` por proyecto (§6) | Un issue real llega a PR en verde sin edición manual de código | Merge por el propietario |
| **F4** | `/corregir-bug`: issue de bug o CI roja → prueba que reproduce → arreglo | Un bug real corregido con su prueba de regresión | Merge |
| **F5** | `/deploy`: despliegue local en la PC del propietario (por ejemplo, Docker Compose) con verificación posterior | El piloto corre en local después de aprobar el despliegue | Aprobación del propietario |
| **F6** | `/fabrica`: encadena F1 a F5 y paraleliza tareas con worktrees o workflows | Una idea pequeña llega a correr en local con solo la puerta de producción | Decisión de facturación (Q2) |

**Proyecto piloto:** cada incremento se prueba con un proyecto real y pequeño, no con ForgeMind mismo, para no mezclar la fábrica con su propio código (Q3).

## 10. Riesgos

| Riesgo | Mitigación |
|---|---|
| La fábrica produce código plausible pero equivocado | Preguntas de discovery, TDD obligatorio, criterios `AC-` verificables, trazabilidad, revisión automática, condiciones de merge automático y puerta de producción |
| La fábrica desactiva sus propias guardas | Rutas protegidas (§5, condición 4) con merge del propietario y hooks que niegan su edición |
| Los prompts de las skills se ignoran | Las reglas duras van en hooks; las skills definen el criterio de terminado y la CI lo comprueba |
| Costo descontrolado en modo desatendido | F6 solo con API key y tope de gasto (Q2); hasta entonces, modo supervisado (§8) |
| Términos de la suscripción | Modo supervisado hasta F5, como riesgo aceptado porque no está cubierto de forma expresa (§8); revisar términos antes de F6 o de cualquier uso de terceros |
| Contexto que se agota en tareas largas | Tareas pequeñas (fase 3), subagentes por tarea y estado en GitHub, no en la conversación |
| Funciones de Claude Code que cambian | Cada skill documenta la versión con la que se probó; el banco de B01 sirve de modelo para comprobaciones por versión |

## 11. Preguntas para el propietario

Respondidas el 26 de diciembre de 2026, salvo Q2.

| # | Pregunta | Respuesta |
|---|---|---|
| Q1 | ¿Qué puertas humanas tiene la fábrica? | **Solo producción.** Spec, plan y merge avanzan solos con las condiciones de §5 (se había recomendado conservar las cuatro) |
| Q2 | Para el modo desatendido (F6): ¿API key de Console con tope de gasto, o consultar a Anthropic el uso de la suscripción? | **Abierta.** Recomendación: API key con tope; decidir antes de F6 |
| Q3 | ¿Cuál es el proyecto piloto de F1 a F5? | **La plataforma agrícola de Culiacán** (caso 5 de B00). Ese caso queda contaminado para B00: si B00 se retoma, el caso 5 se reemplaza por otra idea con su propia rúbrica y fecha |
| Q4 | ¿Dónde se despliega en F5? | **Solo local**, en la PC del propietario. Azure queda fuera del alcance de este plan |
| Q5 | ¿Qué pasa con la API, el Worker y la web de A? | **Congelados** en `main`; la CI los sigue probando y se retoman solo si hace falta un tablero |

## 12. Fuentes oficiales consultadas (26-dic-2026)

- Skills, incluida la fusión de los comandos en skills: https://code.claude.com/docs/en/skills.md
- Subagentes: https://code.claude.com/docs/en/sub-agents.md
- Hooks (eventos, bloqueo con código 2 o `permissionDecision`, `onFailure: "block"`): https://code.claude.com/docs/en/hooks.md
- Modo no interactivo (`claude -p`, `--output-format`, `--permission-mode`): https://code.claude.com/docs/en/headless.md
- Worktrees: https://code.claude.com/docs/en/worktrees.md
- Workflows dinámicos: https://code.claude.com/docs/en/workflows.md
- GitHub Actions y `claude_code_oauth_token`: https://code.claude.com/docs/en/github-actions.md
- Autenticación y `setup-token`: https://code.claude.com/docs/en/authentication.md
- Legal y cumplimiento (OAuth, API key, uso ordinario): https://code.claude.com/docs/en/legal-and-compliance.md
- Agent SDK y su autenticación: https://code.claude.com/docs/en/agent-sdk/overview.md

Las citas de §8 se tomaron de esas páginas mediante una herramienta que resume el contenido; antes de usarlas en una decisión de facturación conviene contrastarlas con la página original.
