# Software Factory · PLAN-003 · Fábrica con agentes sobre Claude Code

**Estado: BORRADOR para revisión del propietario.** Este documento no autoriza implementación, gasto ni cambios de facturación. Reorienta el proyecto y deja en pausa [[PLAN-002-Entrega-B]]. La línea base de producto sigue siendo [[SPEC-001-v0.2]] para lo ya construido en la entrega A.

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
| 2 | Plan | Spec aprobada | Plan técnico con decisiones, riesgos y alternativas |
| 3 | Tasking | Plan aprobado | Tareas pequeñas como issues de GitHub, con dependencias y criterios |
| 4 | Implementación | Una tarea | Rama, pruebas primero (TDD), código y PR en borrador |
| 5 | Revisión y corrección | PR | Revisión automática y correcciones hasta CI en verde y sin hallazgos bloqueantes |
| 6 | Bug fixing | Issue de bug o CI roja en `main` | Prueba que reproduce, corrección y PR |
| 7 | Deploy | `main` en verde | Despliegue al entorno, con verificación posterior |

**Fuera de alcance de este plan:** ofrecer la fábrica a terceros, cobrarla, ejecutarla para clientes o con datos laborales confidenciales. Cada una exige revisar términos y facturación (§8).

## 3. Principios

1. **Claude Code es el motor.** Cada fase es una skill (`.claude/skills/<nombre>/SKILL.md`) que Claude invoca por descripción o con `/<nombre>`. Las tareas aisladas usan subagentes (`.claude/agents/`) con herramientas y modelo restringidos.
2. **GitHub es el estado.** Specs y planes viven en `docs/`, las tareas son issues, el trabajo son PRs, y la verdad sobre calidad es la CI. Nada de estado propio en una base de datos mientras GitHub alcance.
3. **Puertas humanas explícitas** donde un error cuesta caro (§5). Fuera de ellas, la fábrica avanza sola.
4. **Las reglas duras van en hooks, no en prompts.** Un hook `PreToolUse` puede negar una acción (código de salida 2 o `permissionDecision: "deny"`). Las instrucciones en texto se pueden ignorar; un hook no.
5. **Lo probado se reutiliza.** La plantilla de discovery, `validar.cs`, el formato `AC-001 Dado … Cuando … Entonces …`, la plantilla de PR y la revisión automática de CI ya existen y funcionan.
6. **Cada fase deja evidencia revisable**: un documento, un issue, un PR o un log de CI. Si una fase no deja rastro, no se puede auditar ni repetir.

## 4. Arquitectura

```
Idea ──► /discovery ──► spec (docs/specs/) ──► [Puerta 1] ──► /plan ──► plan (docs/plans/)
     ──► [Puerta 2] ──► /tasking ──► issues ──► /implementar (por issue, en worktree)
     ──► PR borrador ──► CI ──► /corregir-ci hasta verde ──► listo para revisión
     ──► claude-code-review ──► /corregir-ci hasta sin hallazgos bloqueantes
     ──► [Puerta 3: merge] ──► main ──► /deploy ──► [Puerta 4: producción] ──► verificación
```

| Pieza | Qué es | Dónde |
|---|---|---|
| Skills de fase | Una por fase, con su plantilla y su criterio de terminado | `.claude/skills/` |
| Subagentes | Implementador TDD, revisor, investigador; cada uno con herramientas limitadas | `.claude/agents/` |
| Hooks | Guardas: no push a `main`, no secretos en commits, no deploy sin aprobación | `.claude/settings.json` |
| Orquestación | Una skill `/fabrica` que encadena fases; para muchas tareas en paralelo, workflows o subagentes en worktrees | `.claude/skills/fabrica/` |
| CI | La que ya existe (build, pruebas, React y `claude-code-review`) | `.github/workflows/` |
| Deploy | GitHub Actions con un *environment* protegido que exige aprobación | `.github/workflows/` |

Claude Code ya ofrece lo necesario para la orquestación:
- **Subagentes en segundo plano**, que corren en paralelo.
- **Worktrees** (`claude --worktree`, o `isolation: worktree` en un subagente), que dan a cada tarea su propia copia del repositorio.
- **Workflows dinámicos**: scripts que coordinan hasta 16 agentes concurrentes por omisión.

No hace falta construir un orquestador.

## 5. Puertas humanas

| Puerta | Qué aprueba el propietario | Por qué no se automatiza |
|---|---|---|
| 1. Spec | Que la spec describe lo que quiere, incluidas las respuestas a las preguntas de discovery | Si la spec está mal, todo lo demás construye lo equivocado con total confianza |
| 2. Plan | Las decisiones de arquitectura, costo y riesgo | Cambiar de arquitectura después es caro |
| 3. Merge | Que el PR entra a `main`, con CI en verde y sin hallazgos bloqueantes | Es el punto de no retorno del código; hoy ya funciona así |
| 4. Producción | El despliegue a un entorno real | Efecto externo e irreversible |

Las puertas 1 y 2 pueden relajarse para proyectos pequeños una vez que la fábrica haya demostrado calidad (§9, F6). Las puertas 3 y 4 se quedan.

## 6. Qué se reutiliza de ForgeMind

| Pieza existente | Uso en la fábrica |
|---|---|
| `docs/evidence/B00/plantilla-discovery-b00.md` | Base de la skill `/discovery`: once secciones, dictamen, hechos contra supuestos, no inventar datos |
| `docs/evidence/B00/validar.cs` y `MarkdownValidator` | Validación estructural de la spec antes de la puerta 1 |
| Formato de criterios `AC-001 Dado … Cuando … Entonces …` | Formato obligatorio de criterios en specs y tareas |
| `.github/pull_request_template.md` | Plantilla de PR de `/implementar` |
| `claude-code-review.yml` | Base de la revisión automática de la fase 5, **con dos cambios**: (1) hoy no revisa borradores y deja el check en rojo a propósito, así que `/implementar` abre el PR en borrador, espera la CI en verde y entonces lo marca como listo; eso no es una puerta humana, porque el merge (puerta 3) sigue siendo del propietario; (2) su matriz de áreas y su prompt son de ForgeMind (rutas `src/ForgeMind.*`, SPEC-001, PLAN-001), así que se parametriza por proyecto: áreas y documentos de reglas en un archivo de configuración del repositorio. Se hace en F3 |
| PLAN-001 y PLAN-002 | Ejemplos de la estructura que debe producir `/plan` |
| API, Worker y web de A | Se quedan congeladas en `main`. Si más adelante hace falta un tablero de la fábrica, la web de A es candidata; no forma parte de este plan |

**Diferencia con la plantilla de B00:** en B00 el modelo responde en un solo turno, así que sus preguntas solo pueden quedar escritas en «Preguntas abiertas». En la fábrica, `/discovery` **sí conversa**: hace las preguntas, espera las respuestas del propietario y luego escribe la spec con ellas.

## 7. Seguridad

- **Hooks de guarda**:
  - No hay `git push` a `main`.
  - No hay commits con archivos de secretos (`.env`, `*.dpapi`, credenciales).
  - No se ejecuta `deploy` sin la aprobación del environment.
  - No se borran ramas ajenas.
- **Hooks que fallan cerrados:** se configuran con `onFailure: "block"` cuando son una puerta. La documentación advierte que, sin eso, no se debe contar con un hook bloqueado como puerta.
- **Permisos por fase.** Discovery y plan no necesitan `Bash`. El implementador sí, pero sin red salvo los registros de paquetes. Deploy es el único con credenciales de nube, y las recibe del environment de GitHub, no del repositorio.
- **Las condiciones de ADR-001** sobre el token (DPAPI, token dedicado, sin compartir) siguen vigentes para cualquier ejecución local con la suscripción.

## 8. Facturación y términos

Esta es la restricción principal, como en B.

| Modo | Cuándo aplica | Estado |
|---|---|---|
| **Interactivo con la suscripción** | El propietario abre Claude Code y lanza cada fase (`/discovery`, `/implementar`, …) | Encaja en el uso ordinario: la página legal no impide que «an end user» use «the unmodified Claude Code binary with their own Claude subscription» |
| **GitHub Action con `CLAUDE_CODE_OAUTH_TOKEN`** | La revisión automática de CI, que ya corre | Documentado de forma explícita para la Action con planes Pro, Max, Ultra, Team y Enterprise |
| **Desatendido** (la fábrica encadena fases sola, de noche o por eventos) | F6 en adelante | La página legal pide API key a quien construye «products or services» con el Agent SDK y supone «ordinary, individual usage» en los límites de la suscripción. **Recomendación: API key de Console con tope de gasto**, o confirmar con Anthropic antes de usar la suscripción |

Hasta F5, la fábrica funciona en modo interactivo: el propietario lanza cada fase y aprueba las puertas. Es más lento que «todo automático», pero cabe en la suscripción sin ambigüedad. El salto a desatendido (F6) es una decisión de facturación aparte (Q2).

## 9. Incrementos

Cada incremento es un PR con evidencia y termina en algo usable.

| # | Incremento | Resultado usable | Puerta de salida |
|---|---|---|---|
| **F0** | Base: `CLAUDE.md` con convenciones, estructura `.claude/`, hooks de guarda | Los hooks bloquean push a `main` y secretos; prueba con casos negativos | Hooks probados |
| **F1** | `/discovery`: idea → preguntas → spec validada | Una spec de una idea real, con preguntas respondidas por el propietario y `validar.cs` en OK | Spec aprobada |
| **F2** | `/plan` y `/tasking`: spec → plan → issues | Plan revisado e issues creados con criterios y dependencias | Plan aprobado |
| **F3** | `/implementar`: issue → worktree → TDD → PR borrador → corregir CI → listo para revisión → corregir hallazgos. Incluye parametrizar `claude-code-review.yml` por proyecto (§6) | Un issue real llega a PR en verde sin edición manual de código | Merge por el propietario |
| **F4** | `/corregir-bug`: issue de bug o CI roja → prueba que reproduce → arreglo | Un bug real corregido con su prueba de regresión | Merge |
| **F5** | `/deploy`: workflow con environment protegido y verificación posterior | Despliegue a un entorno de prueba con aprobación | Aprobación del environment |
| **F6** | `/fabrica`: encadena F1 a F5 y paraleliza tareas con worktrees o workflows | Una idea pequeña llega a un entorno de prueba con solo las puertas humanas | Decisión de facturación (Q2) |

**Proyecto piloto:** cada incremento se prueba con un proyecto real y pequeño, no con ForgeMind mismo, para no mezclar la fábrica con su propio código (Q3).

## 10. Riesgos

| Riesgo | Mitigación |
|---|---|
| La fábrica produce código plausible pero equivocado | Puertas 1 y 2, TDD obligatorio, criterios `AC-` verificables, revisión automática y merge humano |
| Los prompts de las skills se ignoran | Las reglas duras van en hooks; las skills definen el criterio de terminado y la CI lo comprueba |
| Costo descontrolado en modo desatendido | F6 solo con API key y tope de gasto (Q2); hasta entonces, modo interactivo |
| Términos de la suscripción | Uso interactivo hasta F5; revisar términos antes de F6 o de cualquier uso de terceros |
| Contexto que se agota en tareas largas | Tareas pequeñas (fase 3), subagentes por tarea y estado en GitHub, no en la conversación |
| Funciones de Claude Code que cambian | Cada skill documenta la versión con la que se probó; el banco de B01 sirve de modelo para comprobaciones por versión |

## 11. Preguntas abiertas para el propietario

| # | Pregunta | Recomendación |
|---|---|---|
| Q1 | ¿Se aprueban las cuatro puertas humanas de §5? | Sí. Relajar 1 y 2 solo después de F6 |
| Q2 | Para el modo desatendido (F6): ¿API key de Console con tope de gasto, o consultar a Anthropic el uso de la suscripción? | API key con tope; decidir antes de F6, no ahora |
| Q3 | ¿Cuál es el proyecto piloto de F1 a F5? | Uno pequeño y propio, por ejemplo la idea de la plataforma agrícola de Culiacán del caso 5 de B00. Si se elige, ese caso queda contaminado para B00: si B00 se retoma, el caso 5 se reemplaza por otra idea con su propia rúbrica y fecha, en lugar de usarse tal cual |
| Q4 | ¿Dónde se despliega en F5 (Azure, otro proveedor o solo un entorno local)? | Azure, que ya es la nube prevista en ADR-001, con un entorno de prueba barato |
| Q5 | ¿Qué pasa con la API, el Worker y la web de A? | Congelados en `main`; se retoman solo si hace falta un tablero |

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
