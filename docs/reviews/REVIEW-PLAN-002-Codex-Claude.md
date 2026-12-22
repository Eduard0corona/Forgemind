# Contrarrevisión independiente de PLAN-002 y ADR-001 frente al análisis de Codex

- **Revisor:** Claude Code, en un contexto separado del que redactó PLAN-002. Mismo modelo de familia que el autor original: esta revisión **no** es independiente en el sentido de un segundo proveedor, por eso el informe expone la evidencia para que Codex la contraste.
- **Fecha:** 22 de diciembre de 2026.
- **Commit revisado:** `main` [`1f2360f1a75ec583bdc0f764f0f8cca31aed09f0`](https://github.com/Eduard0corona/Forgemind/commit/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0) (squash del PR #15).
- **Alcance:** solo análisis. No se modificó código de producción, PLAN-002, ADR-001 ni `main`. No se hicieron llamadas reales a proveedores ni se usaron credenciales reales.
- **Estado posterior:** los cambios de la sección 6 se aplicaron a PLAN-002 y ADR-001 en el PR #16. El laboratorio de `lab-B-CR-001/` se convirtió en el banco de reenvíos de `docs/evidence/B01/banco-reenvios/`, que además agrega el escenario `stall` (stream detenido después de un 200). Las referencias de línea de este informe son de `1f2360f`, no de la versión corregida.

Abreviaturas de enlaces permanentes:

- `SPEC` = [docs/SPEC-001-v0.2.md @1f2360f](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/docs/SPEC-001-v0.2.md)
- `PLAN` = [docs/PLAN-002-Entrega-B.md @1f2360f](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/docs/PLAN-002-Entrega-B.md)
- `ADR` = [docs/ADR-001-Proveedor-piloto-B.md @1f2360f](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/docs/ADR-001-Proveedor-piloto-B.md)
- `RUNNER` = [src/ForgeMind.Infrastructure/DiscoveryRunner.cs @1f2360f](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/src/ForgeMind.Infrastructure/DiscoveryRunner.cs)

Las referencias tipo `PLAN#L343` se leen como `<enlace de PLAN>#L343`.

---

## 1. Resumen ejecutivo

**Dictamen general: PLAN-002 no está listo para aprobación documental tal como está en `1f2360f`. La arquitectura sí es correcta (GO_WITH_CONDITIONS). El problema principal no es de diseño de ForgeMind, sino de lo que el plan supone del CLI.**

| Punto | Resultado |
|---|---|
| Estado del repositorio | `main` = `1f2360f`. 0 PR abiertos. PR #12, #13, #14 y #15 fusionados. CI de `1f2360f` en verde (SQLite, SQL Server y React/Chrome). Local: `dotnet test` 76/76 en SQLite sobre `1f2360f`. No existen `CLAUDE.md` ni `AGENTS.md` en el repositorio. Los datos del encargo siguen vigentes |
| Hallazgos de Codex confirmados | **2 CONFIRMED** (B-CR-001, B-CR-004) |
| Parcialmente confirmados | **3 PARTIALLY_CONFIRMED** (B-CR-002, B-CR-003, B-CR-006) |
| Diferidos | **1 DEFERRED** (B-CR-005, confirmado como riesgo futuro) |
| Rechazados | **0** |
| Hallazgos nuevos | **8** (B-CR-007 a B-CR-014): 1 BLOCKER asociado a B-CR-001 se reporta dentro de él; nuevos: 3 MAJOR, 5 MINOR |

**Hallazgo decisivo (evidencia de laboratorio, no inferencia).** Con un servidor simulado local, un token ficticio y todo el tráfico externo bloqueado, el CLI 2.1.355 **reenvía la solicitud de inferencia con `CLAUDE_CODE_MAX_RETRIES=0`** en dos casos, y **sin emitir ningún evento `system/api_retry`**:

1. Cuando el stream se corta o falla **después de un 200** (el caso exacto de «solicitud recibida y respuesta perdida»), el CLI repite la petición en modo no streaming (`stream:false`).
2. Cuando la respuesta termina con `stop_reason: "refusal"`, el CLI repite la petición.

Consecuencias:

- `CLAUDE_CODE_MAX_RETRIES=0` **no** garantiza AC-022 por sí sola.
- El respaldo de `PLAN#L344` (detectar `api_retry` en `stream-json`) **no detecta** estos reenvíos.
- La prueba del paso 5 de ADR-001 (puerto cerrado) **daría un falso GO**: con conexión rechazada sí hay una sola petición.
- Existen variables que los suprimen en esa versión (`CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK=1`, `CLAUDE_CODE_DISABLE_REFUSAL_RETRY=1`). No aparecen en las partes de la documentación oficial que se leyeron, así que dependen de la versión y deben verificarse por versión fijada.

**Riesgos principales:**

1. Doble consumo dentro del CLI, invisible para ForgeMind (B-CR-001).
2. Deriva de versión del CLI por autoactualización, que invalida la evidencia de B01 (B-CR-007).
3. Evidencia de B01 contaminada por el entorno heredado; el paso 5 envía tráfico a `api.anthropic.com` aunque `ANTHROPIC_BASE_URL` apunte a localhost (B-CR-004).
4. Construir B02 a B05 antes de medir el valor del método (B-CR-011).

**Recomendación de continuidad:**

- Corregir PLAN-002 y ADR-001 con los cambios de la sección 6 en un PR de documentación.
- Correr el banco sintético de B-CR-001 en Windows con la versión fijada (sin credenciales).
- Iniciar en paralelo el paso 0 de valor (B00) y B02.
- **No** habilitar el proveedor real hasta que el banco pase en todos los escenarios.

---

## 2. Matriz de validación de Codex

| ID | Severidad Codex | Dictamen Claude | Severidad Claude | Evidencia | Acción recomendada | Bloquea |
|---|---|---|---|---|---|---|
| B-CR-001 | BLOCKER | **CONFIRMED** (y Codex subestima una parte) | **BLOCKER** para habilitar el proveedor real. No bloquea B02 ni B03 con CLI falso | Laboratorio: reenvío no streaming y reenvío por `refusal` con `MAX_RETRIES=0`, sin `api_retry` (sección 3.1). `SPEC#L77`, `SPEC#L105`, `PLAN#L343-L344`, `ADR#L132-L154` | Banco sintético por versión con criterio «exactamente una petición de inferencia por intento». Variables de supresión en el entorno del hijo. Eliminar el respaldo como vía de habilitación | Habilitación del proveedor real |
| B-CR-002 | MAJOR | **PARTIALLY_CONFIRMED** | **MINOR** (contradicción documental, error conservador) | Consumer Terms §3 incluye «or where we otherwise explicitly permit it», que `PLAN#L17`, `PLAN#L128` y `ADR#L18` omiten. La página legal de Claude Code incluye una excepción para el binario sin modificar con la propia suscripción | Corregir las citas y documentar los límites de alcance. No cambia la decisión de ADR-001 | No |
| B-CR-003 | MAJOR | **PARTIALLY_CONFIRMED** | **MINOR** | El ABA existe para `resume`, `cancel` y `accept-received-response`. **No** existe para `retry-accepting-duplicate`, porque la regla «una sola vez por ejecución» (`PLAN#L354`) ya lo impide. `ExecutionDecisions` no guarda el estado resultante (`PLAN#L364`) | `Sequence` en `ExecutionDecisions` con índice único y `expectedSequence` en el cuerpo. Guardar `ToStatus`. Sin columna nueva en `Executions` | No (se incorpora en B02) |
| B-CR-004 | MAJOR | **CONFIRMED** | **MAJOR** | `ADR#L52-L66` solo quita 3 variables. No quita `CLAUDE_CODE_USE_BEDROCK/VERTEX/FOUNDRY` (precedencia 1). Laboratorio: sin `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`, el CLI intentó 5 conexiones a `api.anthropic.com:443` aunque `ANTHROPIC_BASE_URL` apuntaba a localhost. Contradice `ADR#L134` | Un único lanzador aislado para todos los pasos. Pruebas de error solo con token ficticio y proxy muerto | El inicio de B01 con token real |
| B-CR-005 | MINOR | **DEFERRED** (confirmado como riesgo futuro) | **INFORMATIONAL** | `PLAN#L365`. Un solo propietario habilitado (`PLAN#L352`) | Documentar que el presupuesto pertenece a la cuenta del proveedor, no al propietario. Ver también la simplificación de B-CR-008 | No |
| B-CR-006 | MINOR | **PARTIALLY_CONFIRMED** | **MINOR** (redacción) + nuevo B-CR-008 | `PLAN#L402` dice «1 en todo el sistema» y luego condiciona solo a «ese proveedor». La configuración por proveedor que propone Codex es sobreingeniería antes de B07. La exclusión mutua en SQL Server con varios Workers **no** queda garantizada (B-CR-008) | Cambiar a «cualquier proveedor real». Fila de compuerta en la transacción DISPATCHED | No en el piloto (un Worker secuencial) |

---

## 3. Análisis individual

### 3.1 B-CR-001 · Consumo duplicado por reintentos internos del CLI

**Afirmación de Codex.** `CLAUDE_CODE_MAX_RETRIES=0` puede no bastar. El respaldo con `system/api_retry` detecta después del doble envío, no lo previene. La prueba con puerto cerrado no demuestra el caso de respuesta perdida.

**Evidencia documental.**

- `SPEC#L105` (AC-022): «Dado un envío aceptado cuya respuesta se pierde Cuando vuelve el ejecutor Entonces se registra BLOCKED con motivo OUTCOME_UNKNOWN y no ocurre un segundo envío automático».
- `SPEC#L77` (§4): «Si se desconoce el resultado tras un envío usar BLOCKED con motivo OUTCOME_UNKNOWN. Reconciliar antes de repetir. **Sin evidencia de no ejecución, exigir una decisión explícita que reconozca el posible doble consumo.**»
- `SPEC#L18` (punto ciego 2): «El estado local por sí solo no impide repetir consumo».
- `PLAN#L343`: «`CLAUDE_CODE_MAX_RETRIES=0`: el CLI no reenvía por su cuenta».
- `PLAN#L344`: el respaldo acepta que «El posible doble consumo ya ocurrió dentro del CLI».
- `ADR#L134`: «Un 401 nunca se reintenta, así que esta prueba usa un error de conexión».
- Documentación oficial ([env-vars](https://code.claude.com/docs/en/env-vars)):
  - `CLAUDE_CODE_MAX_RETRIES`: «Override the number of times to retry failed API requests (default: 10). Retrying can stop earlier on 529 overloaded errors».
  - Hay un mecanismo **separado**, `CLAUDE_CODE_NONSTREAMING_TIMEOUT_RETRIES`: «Limit how many times Claude Code re-sends a non-streaming request that times out».
  - `CLAUDE_CODE_RETRY_WATCHDOG` «Keeps retrying 429 and 529 capacity errors past CLAUDE_CODE_MAX_RETRIES».
  - El comportamiento cambia por versión («Capped at 15 as of v2.1.186; as of v2.1.199…»).

**Evidencia del código.** El código actual no tiene proveedor real. `RUNNER#L80-L85` llama al simulador; la recuperación tras concesión vencida repite la llamada (`RUNNER#L42-L56`), que es lo que B02 debe cambiar. Nada en el código actual mitiga reintentos internos de un subproceso.

**Evidencia experimental (laboratorio de esta revisión).**

- **Montaje:** carpeta `docs/reviews/lab-B-CR-001/` (local, no versionada). Contenido:
  - Un servidor Node que imita `/v1/messages` y cuenta cada petición.
  - Un proxy HTTP «muerto» que registra y rechaza cualquier salida externa.
  - El CLI se lanzó con entorno vacío (`env -i`), `CLAUDE_CONFIG_DIR` y `HOME` temporales, y el token ficticio `sk-ant-oat01-FICTICIO-…`.
  - Se usaron los flags de `PLAN#L331`.
- **Garantía de aislamiento:** ninguna petición llegó a Anthropic. Las salidas externas quedaron registradas y rechazadas por el proxy.
- **Versión:** CLI 2.1.355 en Linux. **No** es la versión que se fijará en Windows; ver «contraargumento».

| Escenario del simulador | `MAX_RETRIES=0`: peticiones de inferencia / eventos `api_retry` | `MAX_RETRIES=2` |
|---|---|---|
| Conexión cortada tras leer el cuerpo (`reset`) | **1** / 0 | 3 / 2 |
| HTTP 500 | **1** / 0 | 3 / 2 |
| HTTP 529 | **1** / 0 | 3 / 2 |
| HTTP 429 | **1** / 0 | 3 / 2 |
| 200 y stream cortado a mitad (`midstream`) | **2** / **0**: la segunda con `stream:false` | 4 / 2 |
| 200 y evento `overloaded_error` en el stream | **2** / **0**: la segunda con `stream:false` | 4 / 2 |
| 200 con `stop_reason: "refusal"` | **2** / **0** | — |
| `midstream` y `overload_stream` + `CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK=1` | **1** / 0 | — |
| `refusal` + `CLAUDE_CODE_DISABLE_REFUSAL_RETRY=1` | **1** / 0 | — |

**Respuestas a las preguntas del encargo.**

- **¿La interpretación de AC-022 que hace Codex es correcta?** Sí en lo sustancial.
  - El texto literal de AC-022 describe la recuperación del ejecutor («Cuando vuelve el ejecutor»).
  - SPEC §4 lo generaliza a **cualquier** repetición sin evidencia de no ejecución.
  - El punto ciego 2 explica que el criterio existe para evitar el consumo repetido.
  - El CLI es un componente que ForgeMind elige, configura y lanza. Un reenvío suyo es un envío automático del sistema, no un evento externo.
- **¿AC-022 controla los reenvíos de ForgeMind, los internos o ambos?**
  - Literalmente, los del ejecutor.
  - Con §4 y el punto ciego 2, ambos.
  - Leer AC-022 como «solo los de ForgeMind» sería precisamente modificar el criterio para facilitar la implementación.
- **¿Envío lógico frente a solicitud HTTP?**
  - La SPEC no los distingue.
  - La unidad de consumo que el proveedor cobra o descuenta de la cuota es la solicitud de inferencia procesada, no el «intento» de ForgeMind.
  - Dos solicitudes HTTP de inferencia procesadas son dos envíos.
- **¿Qué garantiza oficialmente `CLAUDE_CODE_MAX_RETRIES=0`?**
  - Solo «the number of times to retry failed API requests».
  - No promete nada sobre el respaldo no streaming ni sobre el reintento por `refusal`, que el laboratorio muestra fuera de su control.
- **¿Qué depende de la versión?** Según la propia documentación, el tope, el *watchdog* y la semántica de reintentos. Lo observado aquí es de 2.1.355.
- **¿Hay reintentos que la variable no controle?** Sí: respaldo no streaming, `refusal` y el *watchdog* si se define (`PLAN#L343` ya lo excluye).
  - **Hipótesis no verificadas** que el banco debe cubrir: `CLAUDE_CODE_NONSTREAMING_TIMEOUT_RETRIES` cuando la petición no streaming vence por tiempo, `CLAUDE_CODE_DISABLE_MODEL_ACCESS_FALLBACK` y cualquier llamada auxiliar con otro modelo.
- **¿`system/api_retry` basta para afirmar doble consumo?** No, en ninguno de los dos sentidos.
  - Un `api_retry` tras un 429 no implica consumo.
  - La ausencia de `api_retry` no implica ausencia de reenvío (filas 5 a 7).
  - El evento sí trae `error_status` y `no_response`, útiles como **diagnóstico**, no como control.
- **¿La prueba de ADR-001 demuestra una garantía suficiente?** No.
  - Con puerto cerrado el resultado es 1 petición: pasaría la prueba.
  - Aun así, en producción el caso de stream cortado reenvía. Es un falso GO.
- **¿Qué evidencia permitiría aprobar el piloto?**
  - El banco sintético en **Windows con la versión fijada**, con todos los escenarios de la tabla más «200 sin cuerpo y espera hasta el timeout no streaming».
  - Resultado exigido: **exactamente 1 petición de inferencia por invocación** con la configuración del adaptador.
  - Control positivo: con `MAX_RETRIES=2` el conteo debe subir (si no, el banco no es concluyente).
- **¿Se puede distinguir conexión rechazada, solicitud recibida y respuesta perdida en local?** Sí, ya está hecho. El simulador decide en qué punto falla: sin servidor, tras leer el cuerpo, tras los encabezados o tras parte del stream. Además cuenta lo que recibió.

**Contraargumento más fuerte.**

- En el modo (a), con créditos adicionales apagados, el doble consumo cuesta cuota del plan, no dinero.
- Los casos 5 y 6 requieren un fallo de red a mitad de respuesta, que es raro.
- El binario del laboratorio es la compilación instalada en este entorno alojado y podría diferir del de Windows.

Ninguno invalida el hallazgo:

- SPEC §4 no distingue cuota de dinero.
- AC-022 existe precisamente para el caso raro.
- La diferencia entre compilaciones es razón para **exigir** el banco en la versión fijada, no para omitirlo.

**Escenario reproducible.** `lab-B-CR-001/run.sh midstream 0` → `messages_requests=2 api_retry_events=0`.

**Conclusión independiente.**

- **CONFIRMED.**
- Codex **subestima** el riesgo en un punto: supone que el problema es un reintento visible que se detecta tarde. El laboratorio muestra un reenvío **invisible** que el respaldo del plan no detectaría.
- Es BLOCKER para habilitar el proveedor real, no para B02 ni B03 con CLI falso.

**Corrección mínima.**

1. Entorno del hijo: `CLAUDE_CODE_MAX_RETRIES=0`, `CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK=1`, `CLAUDE_CODE_DISABLE_REFUSAL_RETRY=1`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` y `DISABLE_AUTOUPDATER=1`. Nunca `CLAUDE_CODE_RETRY_WATCHDOG`.
2. Sustituir el paso 5 de ADR-001 por el banco sintético. Es la **puerta de habilitación** de cada versión del CLI.
3. Quitar de `PLAN#L344` el respaldo como vía para habilitar:
   - La detección de `api_retry` queda como defensa adicional que clasifica `OUTCOME_UNKNOWN`.
   - Si el banco falla en la versión fijada, el adaptador es NO_GO en esa versión (decisión D1 de la sección 7).
4. Fijar y verificar la versión antes de DISPATCHED (B-CR-007).

**Costo.** Bajo: unas 150 líneas de scripts ya escritas, y cinco variables de entorno. No requiere cambios de esquema.

**Prueba de aceptación.**

- Demuestra el problema: `run.sh midstream 0` sin `DISABLE_NONSTREAMING_FALLBACK` → 2 peticiones.
- Demuestra la corrección: el banco completo con la configuración del adaptador da 1 petición en cada escenario y ≥2 en el control positivo. Se archiva por versión en `docs/evidence/B01/`.

**Impacto sobre el alcance.** Ninguno sobre AC-022. Agrega una puerta por versión del CLI.

**Cuándo resolverlo.**

- En el texto: antes de aprobar PLAN-002.
- En la evidencia: antes de habilitar el proveedor real.

---

### 3.2 B-CR-002 · Interpretación de los términos de Anthropic

**Afirmación de Codex.** La lectura de los términos es incompleta: hay una excepción para lo «expresamente permitido». `setup-token` está documentado para scripts y CI.

**Evidencia documental, con hechos y no interpretaciones.** Fuentes consultadas el 22 de diciembre de 2026.

| Hecho documentado | Fuente |
|---|---|
| Consumer Terms §3, punto 7: «Except when you are accessing our Services via an Anthropic API Key **or where we otherwise explicitly permit it**, to access the Services through automated or non-human means, whether through a bot, script, or otherwise» | [consumer-terms](https://www.anthropic.com/legal/consumer-terms) (vigentes desde el 8 de octubre de 2025) |
| PLAN y ADR citan solo «Except when… via an Anthropic API Key» | `PLAN#L17`, `PLAN#L128`, `ADR#L18` |
| `setup-token` genera un token de un año para «CI pipelines, scripts, or other environments where interactive browser login isn't available» y requiere un plan Pro, Max, Ultra, Team o Enterprise | [authentication](https://code.claude.com/docs/en/authentication) |
| «OAuth authentication is intended exclusively for purchasers of Claude Free, Pro, Max, Ultra, Team, and Enterprise subscription plans and is designed to support ordinary use of Claude Code and other native Anthropic applications» | [legal-and-compliance](https://code.claude.com/docs/en/legal-and-compliance) |
| «Developers building products or services that interact with Claude's capabilities, including those using the Agent SDK, should use API key authentication…» | ídem |
| «Anthropic does not permit third-party developers to offer Claude.ai login into their own applications, or to route requests through Free, Pro, Max, or Ultra plan credentials on behalf of their users» | ídem |
| «Nor does it prevent an end user from signing in to the unmodified Claude Code binary with their own Claude subscription» | ídem |
| «Advertised usage limits for Pro, Max, and Ultra plans assume ordinary, individual usage of Claude Code and the Agent SDK» | ídem |
| «You may not share your Account login information… You also may not make your Account available to anyone else» | Consumer Terms §2 |
| «Anthropic reserves the right to take measures to enforce these restrictions and may do so without prior notice» | legal-and-compliance |

**Interpretaciones razonables (no son garantía jurídica):**

- La documentación oficial de `setup-token` para «scripts» es, con razonable probabilidad, el tipo de permiso explícito al que alude la excepción. El plan describía la situación como «en tensión con los Consumer Terms» (`PLAN#L153`). Con la cita completa, la tensión es menor de lo que el plan presenta.
- ForgeMind en el modo (a):
  - Lanza el binario oficial sin modificar.
  - Usa la suscripción del propio titular.
  - Sirve a un solo usuario que es el titular.
  - No ofrece login a terceros.
  - No enruta solicitudes de terceros.

  Eso encaja en la excepción «end user… unmodified Claude Code binary with their own Claude subscription».
- **Ambigüedad que sigue en pie:** «Developers building products or services… should use API key authentication».
  - ¿Una herramienta personal no comercializada es un «product or service»?
  - El verbo es «should», no «must». La frase siguiente sí prohíbe con claridad el enrutamiento «on behalf of their users», que no aplica a un solo usuario.
- **Observación del laboratorio:** el CLI identifica el uso headless ante el proveedor (`cc_entrypoint=sdk-cli` en la cabecera de facturación del cuerpo). ForgeMind no debe alterar ni ocultar esa identificación.

**Evidencia del código.** `Api/Program.cs#L109` solo admite `Mock`. No hay proveedor real que evaluar.

**Contraargumento más fuerte (a favor de Codex).** El error de cita no es menor en forma: el propietario aceptó un riesgo basándose en una cita truncada. Corregirlo es obligatorio por honestidad documental.

**Escenario.** No aplica. Es documental.

**Conclusión.** **PARTIALLY_CONFIRMED.**

- Codex tiene razón en que la cita está incompleta.
- La corrección **no** cambia materialmente la conclusión de ADR-001. La hace **menos** riesgosa de lo que el documento declara (el error era conservador).
- La severidad correcta es MINOR, no MAJOR: el error no expuso a un riesgo mayor que el aceptado.
- **¿Basta la aceptación de riesgo de Eduardo?** Para un piloto personal, sí, como decisión informada. Una aclaración del proveedor es recomendable, no obligatoria, antes de:
  1. Permitir cualquier acceso de terceros.
  2. Ejecución desatendida o programada.
  3. Uso con información laboral.
- **¿Cambia algo con la web en Azure y el CLI local?**
  - El enrutamiento no cambia mientras la única persona que puede crear análisis sea el titular.
  - Sí cambia la superficie: una web pública con Entra ID mal configurado permitiría que otra identidad lance consumo con la suscripción. Eso violaría la condición 1 de `ADR#L25` y la frase «on behalf of their users».

**Corrección mínima.**

- Corregir las tres citas.
- Agregar a ADR-001 una lista cerrada de límites de alcance (sección 6, cambio A-2).

**Prueba de aceptación.**

- Revisión documental.
- La prueba ya planeada «Un solo usuario (CND-5)» (`PLAN#L450`), que deja otro propietario en 400.

**Impacto sobre el alcance.** Ninguno.

**Cuándo resolverlo.** Antes de aprobar PLAN-002.

---

### 3.3 B-CR-003 · Idempotencia de las decisiones humanas (ABA)

**Afirmación de Codex.**

- Una decisión vieja con otra clave puede aplicarse a un bloqueo posterior con el mismo motivo.
- Propone `expectedStateVersion` y conservar el resultado original.

**Evidencia documental.**

- `PLAN#L354`:
  - El cuerpo es `{ action, expectedReason, acknowledgeDuplicate }`.
  - Responde 409 «si el estado o el motivo ya cambiaron».
  - Responde 400 si `retry-accepting-duplicate` ya se usó.
  - La clave se evalúa antes que el estado.
- `PLAN#L364`: `ExecutionDecisions` = `Id, ExecutionId, OwnerId, Action, FromReason, AcknowledgedDuplicate, IdempotencyKey, DecidedUtc`.

**Evidencia del código.** El endpoint no existe. La consulta de ejecución (`Api/Program.cs#L138-L148`) no expone ninguna versión.

**Análisis de escenarios.**

| Escenario | Diseño actual | Con la corrección mínima |
|---|---|---|
| Misma clave y misma carga | Mismo resultado, una fila. Pero el «nuevo estado» que se devuelve **no se puede reconstruir**: `ToStatus` no se guarda y depende de `ResumeStatus` en ese momento | Devuelve la fila guardada (`ToStatus` del momento) y el estado actual por separado |
| Misma clave, distinta carga | 409 sin cambios. Correcto | Igual |
| Distintas claves, mismo bloqueo (dos pestañas) | Depende de que la transición sea un UPDATE condicional atómico. El plan no lo dice de forma explícita | La segunda pestaña recibe 409 por el índice único `(ExecutionId, Sequence)`, aunque la transición no fuera atómica |
| Distintas claves, bloqueos sucesivos con el mismo motivo (ABA) | **Se acepta** la decisión vieja para `resume`, `cancel` y `accept-received-response` | 409: `expectedSequence` ya no coincide |
| Reanudación concurrente con cancelación | Una gana si el UPDATE es condicional; si no, queda indefinido | Una gana por el índice único; la otra recibe 409 |
| Repetición después de avanzar el estado | «El mismo resultado», pero no definido qué contiene | 200 con la decisión registrada y `currentStatus` aparte |
| Otro propietario | 404 | 404 **antes** de consultar la clave (orden: propietario → clave → estado y secuencia) |
| Repetición aceptando doble consumo | ABA **no posible**: la regla de una sola vez por ejecución devuelve 400 | Igual |

**¿Qué daño produce el ABA real?**

- Una reanudación vieja después de un nuevo QUOTA dispara otro envío que, con la cuota todavía agotada, se rechaza sin ejecución (R3), pero consume una reserva diaria (`PLAN#L455` confirma que las reservas no se devuelven).
- Una cancelación vieja cancela un bloqueo que el usuario no vio; quería cancelar de todos modos.
- `accept-received-response` vieja valida la respuesta de un intento posterior que el usuario no eligió. Ambas son salidas del mismo modelo para la misma entrada, y siguen pasando por la validación.

El daño es bajo y no implica doble consumo, porque la única acción que acepta doble consumo ya está protegida. **Codex exagera la severidad.**

**Contraargumento más fuerte.** Un bloqueo nuevo puede tener otro `retryAfter`. La decisión vieja se tomó con otra información. Es un defecto de semántica de concurrencia real, aunque su impacto sea bajo.

**Alternativas.**

- `StateVersion` en `Executions` obliga a incrementarlo en **todas** las escrituras del Worker. Toca el código de A y su riesgo de regresión es mayor.
- `BlockingAttemptId` no sirve para BUDGET y UNSAFE_ENVIRONMENT, que bloquean antes de un intento despachado.
- **`Sequence` en `ExecutionDecisions`** (tabla nueva, así que no es una columna nueva en un esquema existente) funciona porque toda salida de BLOCKED requiere una decisión (`PLAN#L273-L278`). Entre dos bloqueos siempre hay una fila nueva, así que el número de decisiones es una versión monótona de los episodios de bloqueo.
  - El índice único `(ExecutionId, Sequence)` resuelve la carrera entre pestañas igual en SQLite y en SQL Server.
  - La transición sigue siendo un UPDATE condicional por estado y motivo.

**Conclusión.** **PARTIALLY_CONFIRMED, MINOR.**

**Corrección mínima.**

- `GET` expone `decisionSequence`, que es el número de decisiones registradas.
- El cuerpo de la decisión agrega `expectedSequence`.
- `ExecutionDecisions` agrega `Sequence`, con índice único `(ExecutionId, Sequence)`, y `ToStatus`.
- Orden de evaluación: propietario → clave → secuencia, estado y motivo.

**Pruebas.**

- *Problema:* bloquear por QUOTA, decidir `resume` con K1, volver a bloquear por QUOTA y decidir `resume` con K2 enviando la secuencia vieja. Hoy se aceptaría; con la corrección, 409.
- *Carrera:* dos POST simultáneos con claves distintas y la misma secuencia → exactamente un 200 y un 409, en ambos motores.
- *Repetición:* POST con K1 después de que la ejecución llegó a COMPLETED → 200 con el `ToStatus` original y `currentStatus` igual a COMPLETED.

**Cuándo resolverlo.** En el diseño de B02. Solo exige corregir PLAN §11.3 y §12.

---

### 3.4 B-CR-004 · Seguridad del procedimiento B01

**Afirmación de Codex.** Los pasos 1 a 6 heredan el entorno del usuario. Hay que usar desde el inicio un entorno construido con lista permitida.

**Evidencia documental.**

- `ADR#L52-L66`: elimina solo `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` y `CLAUDE_CODE_RETRY_WATCHDOG`.
- Coloca el token en `$env:` de la sesión de PowerShell, así que **todo** proceso lanzado desde esa consola lo hereda.
- `ADR#L178` reconoce que los pasos anteriores heredan el entorno.
- `ADR#L134` afirma que, con `ANTHROPIC_BASE_URL` en un puerto cerrado, «ninguna petición sale de la PC y el token no llega a ningún servidor».

**Evidencia oficial (precedencia, [authentication](https://code.claude.com/docs/en/authentication)):**

1. `CLAUDE_CODE_USE_BEDROCK`, `CLAUDE_CODE_USE_VERTEX` o `CLAUDE_CODE_USE_FOUNDRY`.
2. `ANTHROPIC_AUTH_TOKEN`.
3. `ANTHROPIC_API_KEY`.
4. `apiKeyHelper`.
5. `CLAUDE_CODE_OAUTH_TOKEN`.

Además:

- La [configuración administrada](https://code.claude.com/docs/en/managed-settings) (`C:\Program Files\ClaudeCode\managed-settings.json`, registro HKLM/HKCU) tiene la precedencia más alta.
- Puede definir `apiKeyHelper` o variables de entorno.
- No está documentado que `CLAUDE_CONFIG_DIR` la excluya.

**Evidencia del laboratorio.** Sin `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, en un éxito contra el simulador el CLI hizo:

- 1 petición de inferencia a `ANTHROPIC_BASE_URL`.
- **5 intentos `CONNECT` a `api.anthropic.com:443`**, que el proxy muerto rechazó.

Con la variable, 0 intentos externos. Así que la afirmación de `ADR#L134` es **falsa** en 2.1.355: con el token real, el paso 5 haría tráfico a Anthropic por otras rutas. Por TLS no se ve si ese tráfico lleva el token; hay que suponer que sí.

**Respuestas.**

- **¿Hay una justificación experimental para heredar el entorno?** Solo como diagnóstico: separar «el CLI funciona» de «el entorno mínimo lo rompe». Eso se logra mejor al revés: arrancar con la lista permitida y agregar variables una por una si falla. No justifica que las pruebas de seguridad y de errores hereden.
- **¿Una configuración heredada puede cobrar por API aunque haya `CLAUDE_CODE_OAUTH_TOKEN`?** Sí:
  - Con `CLAUDE_CODE_USE_*` (precedencia 1), que B01 no elimina.
  - Con `apiKeyHelper` en la configuración administrada.
  - Con `ANTHROPIC_BASE_URL` heredado, que manda el tráfico a una pasarela de terceros.
- **¿Basta eliminar las variables del ADR?** No.
- **Aislamiento en Windows:**
  - Proceso lanzado con `ProcessStartInfo` y `Environment.Clear()`, como en el paso 6b.
  - Directorio bajo `C:\ForgeMindWork`.
  - `CLAUDE_CONFIG_DIR` dedicado.
  - Comprobar que no existen `C:\Program Files\ClaudeCode\managed-settings.json` ni `CLAUDE.md` administrados, ni las claves de registro de política.
  - Cuenta de sistema operativo dedicada (Q5).
- **¿Canarios sintéticos?** Sí. Los de 4b y 4c ya lo son. El paso 4 lee `$HOME\.gitconfig`: conviene sustituirlo por un archivo canario creado para la prueba, para que un fallo no exponga datos reales.
- **¿Riesgo de dirigir errores a un endpoint local con credenciales reales?**
  - Sí: cualquier proceso que escuche en ese puerto recibe el bearer.
  - Además está el tráfico a `api.anthropic.com` descrito arriba.
  - Las pruebas de reintentos deben usar **token ficticio**. No necesitan el real.
- **Qué eliminar de la evidencia:**
  - Rutas con el nombre de usuario (`cwd` en `system/init`).
  - `session_id` y `uuid`: no son secretos, pero no aportan.
  - Cualquier cabecera o variable.
  - Capturas de pantalla con el token de `setup-token`.
  - El historial de PowerShell, si se escribió el token en claro.
  - Revisar `cli.err`.
- **¿La severidad MAJOR es adecuada?** Sí. B01 es la puerta del proveedor real. Una evidencia contaminada o un falso GO tiene el impacto de B-CR-001.

**Contraargumento más fuerte.** En la PC personal de Eduardo probablemente no existen `CLAUDE_CODE_USE_*` ni configuración administrada. Es cierto, pero el procedimiento debe ser correcto por construcción, no por la suerte del entorno, y el riesgo del paso 5 es real con independencia de esas variables.

**Conclusión.** **CONFIRMED, MAJOR.**

**Corrección mínima** (cambio A-3 de la sección 6):

- Una función `Invoke-ClaudeIsolated` que construye el entorno con lista permitida, recibe el token como argumento (nunca en `$env:`) y limpia en `finally`. La usan **todos** los pasos con token real.
- Los pasos de reintentos se mueven al banco sintético (token ficticio y proxy muerto).
- Se agrega una comprobación previa de la configuración administrada.
- Se registra `apiKeySource` del evento `system/init`. En el laboratorio vale `"none"` con token OAuth, lo que descarta el uso de una API key.

**Prueba de aceptación.** El script de B01 imprime la lista exacta de variables y su origen, sin valores. La revisión de la evidencia confirma que todos los JSON se generaron con el lanzador aislado.

**Cuándo resolverlo.** Antes de que Eduardo ejecute B01 con el token real.

---

### 3.5 B-CR-005 · Presupuesto diario global

**Afirmación de Codex.** La clave `Provider + DayUtc` basta para un usuario, pero interferiría con varios propietarios o cuentas.

**Evidencia.**

- `PLAN#L365` define la tabla.
- `PLAN#L352` y `ADR#L25` limitan el proveedor real a un solo `OwnerId` y a una sola persona.

**Respuestas.**

- **¿Defecto actual o riesgo futuro?** Solo riesgo futuro. En B hay un propietario y una suscripción.
- **¿A quién pertenece el presupuesto?**
  - Conceptualmente, a la **cuenta del proveedor** que paga o tiene la cuota (suscripción o workspace de la API), no al propietario de ForgeMind ni a la instalación.
  - `OwnerId` sería incorrecto si varios propietarios compartieran una cuenta: cada uno tendría su propio cupo sobre la misma cuota.
- **¿Hay razón para cambiar el esquema en B?** No.
- **Matiz que nadie señaló:** `DayUtc` en México (UTC-6) reinicia el cupo a las 18:00 hora local. No es un defecto, pero la interfaz debe decirlo.
- **¿Contradice las restricciones del piloto?** No.

**Conclusión.** **DEFERRED** (confirmado como riesgo futuro), INFORMATIONAL. Basta documentar el alcance. Ver también B-CR-008: la fila de compuerta permite reemplazar la tabla por un conteo.

**Cuándo resolverlo.** REQUIRED_BEFORE_MULTIUSER.

---

### 3.6 B-CR-006 · Concurrencia global frente a concurrencia por proveedor

**Afirmación de Codex.**

- El plan dice «una en todo el sistema», pero la condición es por proveedor.
- Con Codex habría dos ejecuciones reales simultáneas.

**Evidencia documental.** `PLAN#L402` dice «1 en todo el sistema, no por Worker» y luego condiciona: «hay **otra** ejecución de ese proveedor…» y «un intento DISPATCHED abierto de **otra** ejecución de ese proveedor».

**Respuestas.**

- **¿Hay contradicción real?** Sí, textual: el título dice global y la condición es por proveedor.
- **¿Tiene impacto antes de B07?** No. Solo hay un proveedor real; `Mock` no cuenta.
- **¿Basta corregir la redacción?** Sí, para esta parte: cambiar «de ese proveedor» por «de cualquier proveedor real». Una sola condición global basta. La configuración por proveedor que propone Codex es **sobreingeniería** antes de B07, y CND-5 ya pide uno global.
- **¿Las comprobaciones condicionales garantizan la exclusión mutua?** No en todos los motores. Esto es nuevo y se detalla como **B-CR-008**:
  - **SQLite:** sí. Serializa escritores y sus transacciones son serializables, así que dos transacciones que se leen mutuamente no pueden confirmar las dos.
  - **SQL Server con READ COMMITTED** (el valor por omisión de LocalDB y el de CI): **no**. Dos Workers que reclaman E1 y E2 a la vez ejecutan cada uno «comprobar que no hay otra en vuelo, y luego marcar la propia». Ninguno ve la fila no confirmada del otro si leyó antes de que el otro escribiera: es *write skew*. Con READ COMMITTED SNAPSHOT (habitual en Azure SQL) es todavía más probable, porque las lecturas no esperan.
  - **Mitigación accidental en el diseño:** el `MERGE … HOLDLOCK` de `ProviderBudgets` bloquea la fila `(Provider, DayUtc)`. Si la comprobación de CND-5 se hace **después** de la reserva en la misma transacción, esa fila serializa las transacciones del mismo proveedor y del mismo día. Falla en tres casos:
    1. El plan no fija ese orden.
    2. No cubre a dos proveedores.
    3. No cubre el cruce de medianoche UTC: dos filas distintas.
- **¿Cómo se garantiza con varios Workers?** Materializando el conflicto:
  - Una tabla de una fila (`RealDispatchGate`).
  - La transacción DISPATCHED **empieza** con `UPDATE RealDispatchGate SET Version = Version + 1 WHERE Id = 1`.
  - Después comprueba CND-5 e inserta el intento.
  - Funciona igual en SQLite y SQL Server, sin `HOLDLOCK` ni `sp_getapplock`.
- **¿Hay riesgo de bloquear la cola de forma permanente?**
  - No: la fila no tiene titular ni concesión, solo serializa transacciones cortas.
  - Las ejecuciones vencidas con DISPATCHED siguen siendo elegibles para pasar a BLOCKED (`PLAN#L402`).
  - El *deadlock* no es posible si todas las transacciones toman la compuerta primero.
- **¿Hay impacto en el piloto?**
  - Hoy, no. El Worker procesa un paso a la vez en un ciclo secuencial ([Worker/Program.cs#L240-L245](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/src/ForgeMind.Worker/Program.cs#L240-L245)).
  - Con un solo Worker, CND-5 se cumple sin ninguna comprobación.

**Conclusión.** **PARTIALLY_CONFIRMED.**

- Codex tiene razón en la contradicción. Su solución es más compleja de lo necesario.
- Ni Codex ni el plan detectaron que el mecanismo propuesto no garantiza la exclusión en SQL Server.

**Prueba de aceptación.** En SQL Server, dos runners con un punto de sincronización (barrera de prueba) entre «comprobar» e «insertar DISPATCHED».

- Sin compuerta, dos DISPATCHED (demuestra el problema).
- Con compuerta, exactamente uno, también en SQLite.

**Cuándo resolverlo.**

- La redacción, antes de aprobar.
- La compuerta, en B02. Alternativa más simple: documentar «un solo Worker con proveedor real» con un mutex con nombre de Windows al arrancar, y dejar la compuerta para REQUIRED_BEFORE_AZURE.

---

## 4. Hallazgos nuevos

### B-CR-007 · La versión del CLI no está fijada de forma verificable · MAJOR

- **Evidencia:**
  - `PLAN#L346` dice «Versión del CLI. Se fija y se registra por intento», sin mecanismo.
  - El CLI tiene autoactualización (`DISABLE_AUTOUPDATER` existe en el binario y el comando `claude update` está en `--help`).
  - La documentación oficial cambia el comportamiento de reintentos y de memoria por versión: «Capped at 15 as of v2.1.186», «as of v2.1.199…», «instruction files in ~/.claude can stop loading in v2.1.347 or later».
  - Eduardo usa Claude Code de forma interactiva en la misma PC. Su CLI se actualiza solo y, si el Worker usa el mismo binario, cambia sin aviso.
- **Escenario:**
  - B01 aprueba el banco en la versión X.
  - Una semana después el CLI se actualiza a Y.
  - En Y, una variable de supresión de B-CR-001 se renombra o desaparece.
  - El adaptador sigue lanzando sin error y vuelve el doble envío invisible.
- **Corrección mínima:**
  - Instalación **dedicada** del CLI para el Worker, en una ruta propia con versión exacta (por ejemplo `C:\ForgeMind\cli\<versión>\`), separada del CLI de desarrollo.
  - `DISABLE_AUTOUPDATER=1` en el entorno del hijo.
  - La comprobación previa del Worker (antes de DISPATCHED) ejecuta `--version`. Si no coincide con la versión fijada en configuración, deja BLOCKED/UNSAFE_ENVIRONMENT sin consumo.
  - Cambiar la versión fijada exige repetir el banco de B-CR-001 y registrarlo.
- **Prueba:** CLI falso que reporta otra versión → BLOCKED/UNSAFE_ENVIRONMENT, 0 invocaciones de análisis y `DispatchCount` sin cambio.
- **Cuándo:** B03, antes de habilitar.

### B-CR-008 · CND-5 no garantiza la exclusión mutua en SQL Server · MINOR en el piloto (REQUIRED_BEFORE_AZURE)

- **Evidencia y corrección:** sección 3.6.
- **Simplificación asociada:** con la compuerta, el límite diario puede ser un `COUNT` de intentos DISPATCHED del día dentro de la misma transacción serializada. Elimina `ProviderBudgets` y las dos sentencias específicas de dialecto de `PLAN#L365`.

### B-CR-009 · Intentos no enviados (`NOT_SENT`) y numeración de intentos ambiguos · MINOR

- **Evidencia:**
  - La PK de `Attempts` es `(ExecutionId, Number)` ([FactoryDb.cs#L178](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/src/ForgeMind.Infrastructure/FactoryDb.cs#L178)).
  - El número es `AttemptCount + 1` (`RUNNER#L35`, `RUNNER#L56`).
  - `PLAN#L402` dice que un rechazo de CND-5 «cierra el intento como `NOT_SENT` y no cuenta para `AttemptCount`».
  - Si la fila `NOT_SENT` queda y `AttemptCount` no sube, el siguiente reclamo inserta el mismo `Number` y viola la PK.
- **Escenario:**
  - La excepción la atrapa el ciclo del Worker y reintenta cada 5 s.
  - `Available()` ordena por `EnqueuedMs` (`RUNNER#L29`), así que la misma ejecución gana siempre el siguiente reclamo.
  - Resultado: **bloqueo de cabeza de cola** para todas las demás.
  - Lo mismo aplica a BUDGET y UNSAFE_ENVIRONMENT si crean intento.
- **Corrección mínima:** definir por escrito una de dos reglas.
  - (a) El intento se crea **solo** en la transacción DISPATCHED. Los rechazos previos no crean fila y `NOT_SENT` desaparece del enum.
  - (b) `Number` es una secuencia monótona de filas que siempre sube. Todos los límites usan `DispatchCount`.

  Se recomienda (a), que es más simple.
- **Prueba:** la de `PLAN#L448` (E3 sin DISPATCHED con E1 en vuelo) debe terminar con una invocación de E3 y sin excepciones registradas.
- **Cuándo:** diseño de B02.

### B-CR-010 · Una respuesta tardía ya pagada se descarta · MINOR

- **Evidencia:**
  - `PLAN#L440`: «Respuesta tardía de un titular vencido: se descarta por el token».
  - `RUNNER#L108` descarta la escritura si venció la concesión.
- **Escenario:**
  - La PC entra en suspensión durante un análisis de 3 minutos. La concesión de 7 minutos vence en tiempo de reloj.
  - Al reanudar, el CLI entrega una respuesta válida, pero la escritura se descarta.
  - La siguiente pasada lleva la ejecución a BLOCKED/OUTCOME_UNKNOWN.
  - Para recuperar el resultado, Eduardo tiene que pagar un segundo envío con `retry-accepting-duplicate`.
  - En una PC personal la suspensión es frecuente, y el riesgo «PC apagada» (`PLAN#L554`) no cubre este caso.
- **Corrección mínima:**
  - Si la concesión venció pero el intento sigue siendo el último y está en DISPATCHED o en BLOCKED/OUTCOME_UNKNOWN sin respuesta, guardar `Response`, `Verdict` y el uso **en la fila del intento**, sin cambiar el estado de la ejecución. Eso habilita `accept-received-response`.
  - Además, el Worker pide al sistema no suspender mientras hay un proceso del CLI en curso (`SetThreadExecutionState(ES_SYSTEM_REQUIRED)` en Windows).
- **Prueba:** reloj de prueba que vence la concesión con el CLI falso en espera. Al responder, el intento guarda la respuesta, la ejecución queda en BLOCKED/OUTCOME_UNKNOWN con `accept-received-response` disponible y hay una sola invocación.
- **Cuándo:** B02 (regla) y B03 (suspensión).

### B-CR-011 · El «paso 0» de valor no está en el tasking y B06 no fija criterios de decisión · MAJOR (producto)

- **Evidencia:**
  - El anexo recomienda medir el valor antes con la importación manual de A07 («NO_GO barato», `PLAN#L643`).
  - El tasking (`PLAN#L491-L497`) y las dependencias (`PLAN#L507-L519`) no lo incluyen.
  - B06 (`PLAN#L496`) pide una «evaluación humana» sin umbrales previos.
  - Se usan n=5 casos, un solo evaluador que además diseñó el método, sin orden aleatorio y sin medir variabilidad.
- **Impacto:**
  - B02 a B05 son la mayor parte del esfuerzo de B. Si el método no aporta valor frente a usar claude.ai directamente, ese trabajo no se justifica.
  - SPEC lo anticipa: «Si logra resultados equivalentes, posponer la infraestructura adicional» (`SPEC#L25`).
- **Corrección mínima:**
  - Agregar **B00 · Medición de valor sin código**, en paralelo con B01 y B02. Eduardo resuelve los 4 casos y una idea propia **no confidencial** en el cliente oficial, con y sin la plantilla, e importa los resultados con A07.
  - Criterios escritos **antes** de ejecutar: por ejemplo, omisiones detectadas que el flujo manual no detectó, falsos positivos, tiempo activo incluyendo la revisión, y un dictamen correcto en el caso de inviabilidad.
  - B03 a B05 quedan condicionados a que B00 no sea NO_GO.
  - En B06, ejecutar cada caso dos veces para estimar la variabilidad. Distinguir la validez estructural (validador) de la calidad funcional (rúbrica).
- **Cuándo:** antes de aprobar PLAN-002 (se agrega la tarea); se ejecuta en paralelo.

### B-CR-012 · No hay condición de clasificación de datos antes de usar información laboral · MAJOR antes de datos laborales; fuera del alcance de B si se limita

- **Evidencia oficial ([data-usage](https://code.claude.com/docs/en/data-usage)):**
  - En cuentas de consumidor (Free, Pro, Max, Ultra), Anthropic entrena con los datos si la opción está activa, «including when you use Claude Code from these accounts».
  - Retención: 5 años si se permite, 30 días si no.
  - Bajo términos comerciales (Team, Enterprise, API) no se entrena por omisión.
- **Evidencia del laboratorio:**
  - El cuerpo de la petición incluye un bloque «Environment» con el directorio de trabajo, la plataforma y la versión del sistema operativo.
  - Existe `CLAUDE_CODE_DISABLE_ENVIRONMENT_INFO`; no se probó.
- **Hueco:** PLAN-002 §4 y §13 no condicionan el tipo de datos. B06 incluye «una idea real» (`PLAN#L496`) sin decir de quién es.
- **Corrección mínima:**
  - En B, solo datos sintéticos o ideas personales no confidenciales, y la opción de entrenamiento de la cuenta revisada y registrada en la evidencia de B01.
  - Antes de cualquier dato laboral:
    1. Autorización del empleador.
    2. Términos comerciales (Team, Enterprise o API).
    3. Un campo de clasificación por proyecto que impida el proveedor real si es «confidencial».
- **Cuándo:** la condición documental, antes de habilitar. Lo demás queda fuera de B.

### B-CR-013 · El aislamiento depende solo de la comprobación de ancestros; hay controles nativos sin usar y la configuración administrada queda fuera · MINOR (MAJOR en un equipo corporativo)

- **Evidencia oficial:**
  - `CLAUDE_CODE_DISABLE_CLAUDE_MDS=1` «prevent loading any CLAUDE.md memory files».
  - `--setting-sources` admite `user,project,local`. Excluir `project` y `local` omite su configuración (incluidos los hooks) y sus reglas.
  - La configuración y el `CLAUDE.md` administrados tienen la máxima precedencia («You can't exclude a managed CLAUDE.md file with claudeMdExcludes»).
  - La memoria «skips the filesystem root», así que en `C:\ForgeMindWork\<id>` el único ancestro relevante es `C:\ForgeMindWork`.
- **Evidencia del laboratorio:** en la compilación 2.1.355 de este entorno, ni un `CLAUDE.md` en el directorio de trabajo ni el hook sembrado se cargaron, con o sin estos controles. **No concluyente:** no reproduce el comportamiento documentado y puede deberse a la compilación alojada. Los canarios 4b y 4c de B01 en Windows siguen siendo necesarios.
- **Corrección mínima:**
  - Defensa en profundidad: mantener la comprobación de ancestros (es barata) y **además** `CLAUDE_CODE_DISABLE_CLAUDE_MDS=1`, `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1` y `--setting-sources user` con el `CLAUDE_CONFIG_DIR` dedicado y vacío de hooks.
  - Ampliar la comprobación previa a la configuración administrada (archivo, `CLAUDE.md` y registro). Si existe, BLOCKED/UNSAFE_ENVIRONMENT.
  - Los canarios de B01 se corren **con** los controles para verificar que son efectivos.
- **Prueba:** CLI falso que registra los argumentos y el entorno; incluye `--setting-sources user` y las dos variables. Prueba de la comprobación previa con un archivo administrado simulado (ruta inyectable).
- **Cuándo:** B03.

### B-CR-014 · La habilitación del proveedor real no tiene una puerta verificable y CND-4 es más estricta que ADR-001 · MINOR

- **Evidencia:**
  - `PLAN#L210` (CND-4): B02 se fusiona «antes de cualquier envío real».
  - `ADR#L31`: «Antes de cualquier envío real **desde ForgeMind**».
  - B01 hace envíos reales manuales antes de B02.
  - `PLAN#L493`: B03 registra el adaptador en el Worker «detrás de configuración», así que tras fusionar B03 bastaría un cambio de configuración para enviar sin los controles de B04 (límites) ni de B05 (interfaz de decisiones).
- **Corrección mínima:**
  - Definir tres categorías con reglas distintas:
    1. **Laboratorio manual aislado (B01):** fuera de ForgeMind, prompts sintéticos, máximo de llamadas declarado.
    2. **Ejecución real desde ForgeMind:** solo después de la puerta de habilitación.
    3. **Piloto funcional (B06).**
  - La puerta de habilitación es el último commit de B04 o un PR propio. Al arrancar, el Worker se niega a registrar el proveedor real si falta cualquier control:
    - versión fijada y verificada;
    - límite por ejecución;
    - `OwnerId` configurado;
    - el banco de B-CR-001 registrado para esa versión.

  Hay una prueba de arranque para cada caso.
- **Cuándo:** antes de aprobar PLAN-002 (texto) y en B04 (código).

---

## 5. Desacuerdos con Codex

| Tipo | Punto |
|---|---|
| **Codex tiene razón** | B-CR-001: la detección no es prevención y el puerto cerrado no demuestra la respuesta perdida. B-CR-002: la cita está truncada. B-CR-004: entorno heredado y lista permitida desde el inicio. B-CR-006: contradicción de redacción |
| **Codex subestima** | B-CR-001: supone reintentos visibles. El laboratorio muestra reenvíos sin `api_retry`, fuera de `MAX_RETRIES`. B-CR-006: no detecta que el mecanismo no garantiza la exclusión en SQL Server |
| **Codex exagera** | B-CR-002 como MAJOR: el error era conservador y no cambia la decisión. B-CR-003 como MAJOR: el único caso con doble consumo ya está protegido. B-CR-005 como MINOR: hoy no hay defecto |
| **Complejidad innecesaria** | B-CR-006: límites configurables por proveedor antes de B07. B-CR-003: `StateVersion` en `Executions` obliga a tocar todas las escrituras de A; la secuencia en la tabla nueva logra lo mismo |
| **Codex está equivocado** | En ningún hallazgo hay un error de hecho. Las discrepancias son de severidad y de solución |
| **Desacuerdos pendientes y evidencia que los resuelve** | (1) Si las variables de supresión existen y funcionan en la versión de Windows → banco sintético en Windows. (2) Si `CLAUDE.md` y los hooks de ancestros se cargan en Windows → canarios 4b y 4c con y sin controles. (3) Si la autorización de `setup-token` para «scripts» cubre ForgeMind → solo Anthropic puede confirmarlo; mientras tanto es un riesgo aceptado (D-3) |

---

## 6. Cambios propuestos a PLAN-002 y ADR-001

Cambios localizados y listos para aplicar en un PR de documentación. Los números de línea son de `1f2360f`.

### PLAN-002

| # | Sección | Problema | Cambio propuesto | Justificación | Criterio |
|---|---|---|---|---|---|
| P-1 | §1, viñeta 2 (`L17`) y §6.1 «Términos» (`L128`) | Cita truncada | Sustituir por: «Consumer Terms §3 prohíben el acceso «through automated or non-human means» «Except when you are accessing our Services via an Anthropic API Key **or where we otherwise explicitly permit it**». La documentación de Claude Code ofrece `setup-token` para «CI pipelines, scripts». La página legal excluye de la prohibición a «an end user… signing in to the unmodified Claude Code binary with their own Claude subscription» y recomienda («should») API key a quien construye productos o servicios. **Inferencia:** el modo (a) para un único titular encaja en esa excepción. No es una garantía jurídica» | B-CR-002 | — |
| P-2 | §6.3, última fila (`L153`) | «En tensión con los Consumer Terms» sobrestima el riesgo | «Documentada para scripts y CI. Ambigüedad residual: «should use API key» para productos o servicios» | B-CR-002 | — |
| P-3 | §11.2, «Entorno» (`L343`) | `MAX_RETRIES=0` no basta | Sustituir la viñeta por: «Variables de supresión de reenvíos: `CLAUDE_CODE_MAX_RETRIES=0`, `CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK=1`, `CLAUDE_CODE_DISABLE_REFUSAL_RETRY=1`. Además `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, `DISABLE_AUTOUPDATER=1`, `CLAUDE_CODE_DISABLE_CLAUDE_MDS=1` y `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1`. Nunca `CLAUDE_CODE_RETRY_WATCHDOG`. Las dos primeras de supresión se observaron en el binario 2.1.355 y no en la documentación leída: su efecto se verifica en cada versión con el banco de B01 (§11.2 bis)» | B-CR-001, 007, 013 | AC-022 |
| P-4 | §11.2, «Respaldo» (`L344`) | El respaldo no detecta los reenvíos observados y no es prevención | Sustituir por: «**Banco de reenvíos (puerta por versión).** Antes de habilitar una versión del CLI se ejecuta el banco sintético (servidor simulado local, token ficticio, salida externa bloqueada) con los escenarios: conexión rechazada, corte tras leer el cuerpo, 429, 500, 529, stream cortado tras 200, error en el stream tras 200, `refusal` y timeout no streaming. Criterio: exactamente una petición de inferencia por invocación, y control positivo con `MAX_RETRIES=2` que muestre más de una. Si no se cumple, esa versión es NO_GO para el adaptador (D-1). La detección de `system/api_retry` en `stream-json` queda como defensa adicional: cualquier evento clasifica el intento como `OUTCOME_UNKNOWN`» | B-CR-001 | AC-022 |
| P-5 | §11.2, argumentos (`L331`) | Sin control nativo de fuentes de configuración | Agregar `--setting-sources user` | B-CR-013 | AC-013, AC-017 |
| P-6 | §11.2, «Versión del CLI» (`L346`) | Sin mecanismo | «Instalación dedicada para el Worker con versión exacta, separada del CLI de desarrollo. La comprobación previa compara `--version` con la versión configurada; si difiere, BLOCKED/UNSAFE_ENVIRONMENT sin consumo. Cambiar de versión exige repetir el banco» | B-CR-007 | AC-022 |
| P-7 | §7, comprobación previa (`L186`) | La configuración administrada queda fuera | Agregar: «…y que no existen `C:\Program Files\ClaudeCode\managed-settings.json`, `C:\Program Files\ClaudeCode\CLAUDE.md` ni valores de política de Claude Code en HKLM o HKCU» | B-CR-013 | AC-013 |
| P-8 | §11.3, fila de decisiones (`L354`) | ABA y respuesta no reconstruible | Cuerpo `{ action, expectedReason, expectedSequence, acknowledgeDuplicate }`. Orden de evaluación: propietario (404) → clave (misma carga: 200 con la decisión guardada; otra carga: 409) → secuencia, estado y motivo (409 si no coinciden). El GET expone `decisionSequence` | B-CR-003 | SPEC §4 |
| P-9 | §12, ExecutionDecisions (`L364`) | Faltan columnas | Agregar `Sequence int` con índice único `(ExecutionId, Sequence)` y `ToStatus` | B-CR-003 | SPEC §4 |
| P-10 | §12 y §15 (`L365`, `L398`) | Concurrencia y presupuesto | Opción recomendada: tabla `RealDispatchGate` de una fila. La transacción DISPATCHED empieza con `UPDATE … SET Version = Version + 1 WHERE Id = 1`, después comprueba CND-5 y el límite diario con `COUNT` de los DISPATCHED del día, y después inserta el intento. Sustituye a `ProviderBudgets`. Si se conserva `ProviderBudgets`, fijar el orden «reserva → comprobación» y documentar que no cubre dos proveedores ni la medianoche UTC | B-CR-006, 008, 005 | AC-019 |
| P-11 | §15, concurrencia (`L402`) | Contradicción global y por proveedor | Sustituir «de ese proveedor» por «de cualquier proveedor real» en las dos condiciones | B-CR-006 | CND-5 |
| P-12 | §12 y §15, intentos | `NOT_SENT` ambiguo | «El intento se crea solo en la transacción DISPATCHED. Los rechazos previos (CND-5, BUDGET, UNSAFE_ENVIRONMENT, versión) no crean fila.» Quitar `NOT_SENT` del enum | B-CR-009 | AC-011 |
| P-13 | §17, respuesta tardía (`L440`) | Se descarta una respuesta pagada | «Si la concesión venció y el intento sigue siendo el último, en DISPATCHED o en BLOCKED/OUTCOME_UNKNOWN sin respuesta, se guarda la respuesta en el intento sin cambiar el estado. `accept-received-response` queda disponible.» Agregar la prevención de suspensión a §11.2 | B-CR-010 | AC-022 |
| P-14 | §20 y §21 | Falta el paso 0 | Agregar B00 (medición de valor sin código, criterios previos) en paralelo con B01 y B02, con dependencia `B00 → B03` (si es NO_GO, no se continúa) | B-CR-011 | T04 |
| P-15 | §20, B06 (`L496`) | Sin umbrales | «Criterios de decisión escritos y fechados antes de la primera ejecución. Cada caso se ejecuta dos veces. Se separa la validez estructural de la calidad funcional. La idea real es personal y no confidencial» | B-CR-011, 012 | T04 |
| P-16 | §8, CND-4 (`L210`) | Más estricta que ADR | «…antes de cualquier envío real **desde ForgeMind**. El laboratorio manual de B01 es independiente.» Agregar **CND-6** con la puerta de habilitación y **CND-7**: en B, solo datos sintéticos o personales no confidenciales | B-CR-014, 012 | — |
| P-17 | §4 Exclusiones | Datos laborales | «Información de proyectos laborales: requiere autorización del empleador, términos comerciales y clasificación por proyecto. Fuera de B» | B-CR-012 | AC-013 |
| P-18 | §19, prueba de contrato del adaptador (`L481`) | Contrato del entorno incompleto | Agregar a la verificación de entorno exacto las variables de P-3, `--setting-sources user` y la ausencia de `CLAUDE_CODE_USE_*`, `ANTHROPIC_BASE_URL` y proxies | B-CR-004, 013 | AC-017 |

### ADR-001

| # | Sección | Problema | Cambio propuesto | Justificación |
|---|---|---|---|---|
| A-1 | Riesgo aceptado (`L18`) | Cita truncada | Igual que P-1, con la excepción de «unmodified Claude Code binary with their own Claude subscription» | B-CR-002 |
| A-2 | Condiciones obligatorias (`L23-L31`) | Faltan límites de alcance | Agregar: «8. No se comparte el acceso, ni siquiera de lectura, a un ForgeMind con proveedor real. 9. No se revende ni se ofrece como servicio. 10. Antes de exponer la web fuera de loopback (Azure), una lista permitida de identidades de un solo elemento. 11. En B, solo datos sintéticos o personales no confidenciales. 12. Revisar de nuevo los términos antes de cualquier ejecución desatendida, de acceso de terceros o con datos laborales» | B-CR-002, 012 |
| A-3 | Pasos 1 a 6 | Entorno heredado | Sustituir por la función `Invoke-ClaudeIsolated($token, $extraEnv, $stdin, $out)` basada en el paso 6b: `Environment.Clear()`, lista permitida, variables de P-3, token como parámetro. Todos los pasos con token real la usan. El token nunca va en `$env:` y se limpia en `finally` | B-CR-004 |
| A-4 | Paso 1 | Configuración administrada | Agregar la comprobación de `C:\Program Files\ClaudeCode\managed-settings.json` y `CLAUDE.md`, y de las claves de política en el registro. Si existen, detenerse | B-CR-004, 013 |
| A-5 | Paso 4 | Lee un archivo real | Sustituir `$HOME\.gitconfig` por un archivo canario creado para la prueba | B-CR-004 |
| A-6 | Paso 5 (`L132-L154`) | Falso GO y tráfico a api.anthropic.com | Sustituir por el banco sintético (`docs/reviews/lab-B-CR-001/` adaptado a Windows): servidor simulado, **token ficticio**, `HTTPS_PROXY` hacia un proxy local que rechaza y registra, `NO_PROXY=127.0.0.1`. Eliminar la afirmación «ninguna petición sale de la PC» | B-CR-001, 004 |
| A-7 | Paso 6b | Lista de variables | Agregar las variables de P-3 y `--setting-sources user`. Registrar `apiKeySource` de `system/init` (debe ser `"none"`) | B-CR-004, 013 |
| A-8 | Tabla «Qué registrar» (`L215`) | Fila 6 | «Banco de reenvíos: tabla de escenarios con el conteo de peticiones de inferencia. Criterio: 1 en todos, con control positivo mayor que 1. Si falla, el resultado de B01 es NO_GO para esa versión» | B-CR-001 |
| A-9 | Tabla, filas nuevas | Faltan registros | «Versión fijada e instalación dedicada (B-CR-007)», «Opción de entrenamiento de la cuenta revisada (B-CR-012)» y «Sin configuración administrada (A-4)» | — |

---

## 7. Decisiones pendientes del propietario

Solo se listan las que requieren a Eduardo. Q2, Q4, Q5, Q7 y Q8 de PLAN-002 §25 siguen abiertas sin cambios; Q6 se mantiene.

### D-1 · ¿Qué hacer si el banco de reenvíos falla en la versión de Windows?

| Opción | Ventajas | Desventajas |
|---|---|---|
| (a) NO_GO del adaptador en esa versión y esperar una versión que pase; mientras, importación manual de A07 | Cumple AC-022 sin interpretación | Retrasa el piloto real |
| (b) Modo (b): API key con tope y un adaptador directo con el SDK oficial de C# y `MaxRetries = 0` controlado por ForgeMind | Control total de los reintentos y `--bare` disponible. Aísla mejor | Gasto real (requiere autorización escrita según PA-002) y un adaptador más |
| (c) Aceptar reenvíos internos detectables | Rápido | **Modifica SPEC §4 y AC-022** en su intención. Requiere una enmienda de SPEC, no solo un ADR. No recomendable |

- **Recomendación:** (a); si el valor de B00 lo justifica, (b).
- **Si se aplaza:** no bloquea nada hasta que exista el resultado del banco en Windows.

### D-2 · ¿Agregar B00 (medición de valor sin código) y condicionar B03 a su resultado?

- **Ventaja:** la prueba más barata de que el método aporta. Evita invertir en B03 a B05 si no aporta.
- **Desventaja:** horas de trabajo manual de Eduardo y el riesgo de sesgo del evaluador (se mitiga con criterios previos).
- **Recomendación:** sí, en paralelo con B01 y B02.
- **Si se aplaza:** se puede terminar B05 antes de saber si se necesita.

### D-3 · ¿Mantener la aceptación de riesgo contractual con la cita corregida, o consultar a Anthropic?

- **Opciones:**
  1. Mantenerla con las condiciones A-2.
  2. Consultar antes del piloto.
- **Recomendación:** mantenerla para el piloto personal. Consultar antes de Azure con acceso externo, de cualquier ejecución desatendida o de datos laborales.
- **Si se aplaza:** sin consecuencia para B.

### D-4 · ¿Confirmar que B usa solo datos sintéticos o personales no confidenciales?

- **Recomendación:** sí.
- **Si no se confirma:** antes de B06 se necesita la decisión sobre términos comerciales y la autorización del empleador.

### D-5 · ¿Diferir el límite diario o simplificarlo con la compuerta?

- **Opciones:**
  1. Conservar `ProviderBudgets` como está.
  2. Sustituirlo por la compuerta más un `COUNT` (P-10).
  3. Diferirlo: AC-019 queda cubierto por el límite por ejecución, porque el criterio habla de «una ejecución».
- **Recomendación:** opción 2. Conserva la protección de PA-002 con menos código.
- **Si se aplaza:** B04 implementa la versión más compleja.

---

## 8. Dictamen final por etapa

| Elemento | Dictamen | Condiciones verificables |
|---|---|---|
| Arquitectura de B (Worker existente + adaptador CLI + contrato propio) | **GO_WITH_CONDITIONS** | P-3, P-4, P-6 y P-10 incorporados al plan |
| Aprobación documental de PLAN-002 | **NO_GO en `1f2360f`**. GO_WITH_CONDITIONS tras un PR con P-1 a P-18 y A-1 a A-9 | El PR pasa la revisión independiente sin BLOCKER ni MAJOR, y Codex resuelve los desacuerdos de la sección 5 |
| B01a: banco sintético, sin credenciales | **GO** | En la PC de Eduardo con la versión que se fijará. Ya ejecutado en Linux 2.1.355 en esta revisión |
| B01b: pruebas manuales con token real | **GO_WITH_CONDITIONS** | ADR corregido (A-3 a A-9). Comprobación de la configuración administrada. CND-2 verificada antes |
| Inicio de B02 | **GO_WITH_CONDITIONS** (requiere autorización explícita del propietario) | Diseño con B-CR-003, 009 y 010 y la compuerta de B-CR-008. Solo proveedor falso en memoria |
| B03 con CLI falso | **GO_WITH_CONDITIONS** | Accesorios de B01. Adaptador **no** registrable en producción hasta la puerta de B-CR-014. B00 no es NO_GO |
| Habilitación del proveedor real | **NO_GO hoy** | Banco en Windows con la versión fijada: 1 petición por escenario. Instalación dedicada. B02 a B04 fusionados. Puerta de arranque con pruebas. CND-2. D-1 y D-4 resueltas |
| Piloto B06 | **NOT_YET_EVALUABLE** | Habilitación en GO. B05 fusionado. Criterios de decisión escritos antes |
| Codex (B07) | **NOT_YET_EVALUABLE** | B06 en GO. Aislamiento de lectura de disco. Saldo de créditos en 0. Mismo banco de reenvíos adaptado a Codex |
| Despliegue en Azure | **NOT_YET_EVALUABLE** | B06 en GO. Estimación de costo aprobada. Entra ID con lista permitida de un elemento. Compuerta de B-CR-008 (varios Workers o cola remota). D-3 revisada |

---

## 9. Estrategia de implementación

**Orden y PR:**

1. **PR-doc**, con cambios de la sección 6.
   - Revisión independiente.
   - Codex resuelve los desacuerdos.
   - Autorización del propietario.
2. **En paralelo, sin código:**
   - **B00:** medición de valor, a cargo de Eduardo.
   - **B01a:** banco sintético en Windows, a cargo de Eduardo o de un agente con el script.
   - **B01b:** pruebas manuales con token real, con el ADR corregido.
3. **B02** (contrato, estados, recuperación, decisiones con secuencia, compuerta e intentos solo en DISPATCHED). Puede empezar en cuanto se apruebe PR-doc, sin esperar a B01.
4. **B03** (adaptador con CLI falso, instalación dedicada, versión verificada y controles nativos de aislamiento).
   - Requiere los accesorios de B01b y que B00 no sea NO_GO.
   - El adaptador no se registra en producción.
5. **B04** (límite por ejecución, límite diario por compuerta, uso medido y estimado) **+ puerta de habilitación** con pruebas de arranque. Es el único punto donde el proveedor real se vuelve habilitable.
6. **B05** (interfaz). Puede avanzar en paralelo con B04 sobre la API de B02.
7. **B06** (piloto).

**Dependencias obligatorias:**

```
PR-doc → B02 → B03 → B04(+puerta) → B06
B01a, B01b → B03
B00 → B03 (si NO_GO, se detiene)
B02 → B05 → B06
```

**Se puede diferir hasta después del MVP sin debilitar AC-010, AC-019 ni AC-022:**

| Capacidad | Clasificación |
|---|---|
| R1, R2 (DISPATCHED antes del proceso; recuperación sin reinvocar) | REQUIRED_BEFORE_REAL_PROVIDER |
| Concesión por proveedor (timeout + margen) y Job Object | REQUIRED_BEFORE_REAL_PROVIDER |
| BLOCKED QUOTA y OUTCOME_UNKNOWN, CANCELLED | REQUIRED_FOR_B |
| AUTH_REQUIRED (T05) | REQUIRED_FOR_B (sujeto a Q6) |
| UNSAFE_ENVIRONMENT y comprobación previa (incluidas versión y configuración administrada) | REQUIRED_BEFORE_REAL_PROVIDER |
| Banco de reenvíos por versión e instalación dedicada | REQUIRED_BEFORE_REAL_PROVIDER |
| ExecutionDecisions con secuencia; `resume`, `retry-accepting-duplicate`, `cancel` | REQUIRED_FOR_B (SPEC §4) |
| `accept-received-response` | OPTIONAL (útil con B-CR-010; la alternativa es importar con A07) |
| Límite por ejecución (2 + 1 repetición) | REQUIRED_FOR_B (es el que cumple AC-019) |
| Límite diario | OPTIONAL según AC-019; recomendado por PA-002 (D-5). REQUIRED_BEFORE_UNATTENDED |
| Compuerta de exclusión para varios Workers | REQUIRED_BEFORE_AZURE (en B basta un Worker) |
| Reglas de elegibilidad de CND-5 para varios Workers (`PLAN#L402`) | REQUIRED_BEFORE_AZURE; con la compuerta se reducen a una comprobación |
| Excepción del modo (b) para 400 por saldo | OUT_OF_SCOPE mientras se use el modo (a) |
| Reanudación programada tras `retryAfter` | REQUIRED_BEFORE_UNATTENDED |
| Aviso de caducidad del token en la interfaz | OPTIONAL |
| Presupuesto por cuenta o propietario | REQUIRED_BEFORE_MULTIUSER |
| Entra ID, API de cola remota | REQUIRED_BEFORE_AZURE |
| Clasificación de datos por proyecto y términos comerciales | OUT_OF_SCOPE en B con la condición CND-7; obligatorio antes de datos laborales |
| Codex | OUT_OF_SCOPE en B (B07) |

**¿Demasiada complejidad para un piloto personal?** En parte, sí.

- La lógica de elegibilidad de CND-5 para varios Workers, los upserts de `ProviderBudgets` en dos dialectos y la excepción del modo (b) protegen contra escenarios que el piloto no tiene: un Worker, el modo (a) y un usuario.
- Con la compuerta de una fila y un `COUNT`, el núcleo queda más simple y sigue siendo correcto cuando haya varios Workers.
- Lo que **no** se debe recortar: R1, R2, la puerta por versión del CLI y la decisión explícita de SPEC §4.

---

## 10. Fuentes y evidencia

### Comprobado en esta revisión

| Evidencia | Detalle |
|---|---|
| Estado del repositorio | `git log origin/main`: `1f2360f`. `gh api pulls?state=all`: #12 a #15 fusionados, 0 abiertos. Check runs de `1f2360f`: SQLite, SQL Server y React/Chrome en verde |
| Pruebas locales | `dotnet test -c Release` sobre `1f2360f`: 76/76 en SQLite (sin LocalDB en este entorno) |
| Laboratorio de reenvíos | `docs/reviews/lab-B-CR-001/` (local): `mock.js`, `run.sh` y `resultados-2.1.355-linux.txt`. CLI 2.1.355 en Linux, token ficticio, `env -i`, proxy muerto. Ninguna petición salió del equipo |
| Código citado | `RUNNER#L10-L11`, `RUNNER#L14-L17`, `RUNNER#L29`, `RUNNER#L35`, `RUNNER#L42-L56`, `RUNNER#L80-L85`, `RUNNER#L100`, `RUNNER#L108`. [FactoryDb.cs#L178](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/src/ForgeMind.Infrastructure/FactoryDb.cs#L178). [Worker/Program.cs#L240-L245](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/src/ForgeMind.Worker/Program.cs#L240-L245). [Api/Program.cs#L109](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/src/ForgeMind.Api/Program.cs#L109), [#L138-L148](https://github.com/Eduard0corona/Forgemind/blob/1f2360f1a75ec583bdc0f764f0f8cca31aed09f0/src/ForgeMind.Api/Program.cs#L138-L148) |
| Especificación | `SPEC#L18`, `SPEC#L25`, `SPEC#L77`, `SPEC#L102`, `SPEC#L105` |

### Fuentes oficiales (consultadas el 22 de diciembre de 2026)

- https://www.anthropic.com/legal/consumer-terms (§2, §3 punto 7, §4)
- https://code.claude.com/docs/en/legal-and-compliance
- https://code.claude.com/docs/en/authentication (precedencia, `setup-token`)
- https://code.claude.com/docs/en/headless (`is_error`, `system/api_retry`, `--bare`)
- https://code.claude.com/docs/en/cli-reference
- https://code.claude.com/docs/en/env-vars (`CLAUDE_CODE_MAX_RETRIES`, `CLAUDE_CODE_NONSTREAMING_TIMEOUT_RETRIES`, `CLAUDE_CODE_RETRY_WATCHDOG`, `CLAUDE_CONFIG_DIR`, `CLAUDE_CODE_DISABLE_CLAUDE_MDS`). Lectura literal de la primera parte; la parte intermedia se obtuvo mediante resumen y la final no se leyó
- https://code.claude.com/docs/en/settings (precedencia de configuración)
- https://code.claude.com/docs/en/managed-settings (rutas en Windows). Lectura parcial
- https://code.claude.com/docs/en/memory (carga desde ancestros, omisión de la raíz, `CLAUDE.md` administrado)
- https://code.claude.com/docs/en/data-usage (entrenamiento y retención por tipo de cuenta)

### Inferencias y suposiciones (no comprobadas)

- Que el comportamiento de reenvíos de 2.1.355 en Linux coincide con el de la versión que se fijará en Windows. **Hay que comprobarlo con el banco.**
- Que el tráfico a `api.anthropic.com` observado sin `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` lleva el token. No visible por TLS.
- La interpretación contractual de la sección 3.2. No es una garantía jurídica.
- El *write skew* en SQL Server (B-CR-008) se deduce del nivel de aislamiento por omisión. No se reprodujo con una prueba en esta revisión (no hay LocalDB en este entorno). La prueba propuesta lo demostraría.
- La no carga de `CLAUDE.md` y hooks en el laboratorio puede deberse a la compilación alojada. No se usa como evidencia a favor ni en contra.

### No verificado

- `CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK`, `CLAUDE_CODE_DISABLE_REFUSAL_RETRY` y `DISABLE_AUTOUPDATER` en la documentación oficial: se encontraron en el binario y se probaron las dos primeras, pero no aparecen en las partes leídas de la página de variables.
- La entrada de `apiKeyHelper` en settings-reference.
- Si la configuración administrada depende de `CLAUDE_CONFIG_DIR`.
- El escenario «timeout no streaming» del banco (`CLAUDE_CODE_NONSTREAMING_TIMEOUT_RETRIES`).

---

## Anexo · Segunda revisión de Codex sobre el PR #16 (B-CR-015 a B-CR-020)

Validados por Claude contra el banco y los documentos del PR #16 en `dc9161d`. Los seis se corrigen en el mismo PR.

| ID | Severidad Codex | Dictamen Claude | Evidencia | Corrección |
|---|---|---|---|---|
| B-CR-015 | BLOCKER | **CONFIRMED**, BLOCKER | Reproducido con un CLI falso que envía una vez y se cuelga en todos los escenarios: el banco daba **PASA**. Con un CLI colgado, un reenvío posterior al timeout del banco no se vería | Criterio de terminación por escenario: `ok` termina solo con código 0 y `is_error=false`; los errores terminan solos con `result` e `is_error=true`; solo `stall` termina por timeout. El timeout por omisión pasa a ser el del adaptador (300 s); con uno menor, el veredicto es `PASA_TIMEOUT_REDUCIDO` y no habilita. Con la corrección, el mismo CLI falso da **FALLA** y el CLI real 2.1.355 sigue en **PASA**. `stall` con 300 s: una sola petición |
| B-CR-016 | MAJOR | **CONFIRMED**, MAJOR | El filtro `path -like "/v1/messages*"` contaba `/v1/messages/count_tokens`. Reproducido con un CLI falso: 2 peticiones donde había 1 inferencia. El error produce falsos FALLA, no falsos PASA, pero invalida el conteo | Solo cuenta `POST /v1/messages` con o sin query. Las demás rutas van a la columna `Auxiliares` |
| B-CR-017 | MAJOR | **CONFIRMED**, MAJOR | El banco usaba `stream-json` y PLAN-002 §11.2 fijaba `--output-format json`, mientras la defensa adicional ya suponía `stream-json`. El comportamiento de reenvío podría depender del formato | El adaptador usa `--verbose --output-format stream-json` (PLAN §11.2) y el lanzador de ADR-001 también. El formato forma parte del contrato verificado por el banco. Además se elimina la llamada duplicada con el token real del paso 3 |
| B-CR-018 | MAJOR | **CONFIRMED**, MAJOR | §20 hacía de B04 el punto de habilitación y §21 ponía B04 antes de B05. Sin la interfaz, un BLOCKED solo se resuelve con llamadas manuales a la API y la confirmación de doble consumo de SPEC §4 no tiene pantalla | Nuevo PR **BH** después de B05 y B01 en GO. B04 solo implementa la comprobación de arranque. Diagrama y orden de PR actualizados |
| B-CR-019 | MINOR | **CONFIRMED**, MINOR | Con la compuerta, si la barrera va después del `UPDATE` de `RealDispatchGate`, el primer runner espera en la barrera con el bloqueo y el segundo espera el bloqueo: la prueba se cuelga | Con compuerta, la barrera va antes del `UPDATE` con las transacciones ya abiertas; sin compuerta, entre comprobar e insertar. Barrera y espera con timeout; `busy_timeout` en SQLite |
| B-CR-020 | MINOR | **CONFIRMED**, MINOR | B00 citaba «los cuatro casos de referencia», pero el arnés de A no se versionó y no había textos, rúbrica ni hoja de registro. El procedimiento de A07 además pedía «una idea real de su trabajo», en conflicto con CND-7 | `docs/evidence/B00/README.md`: textos canónicos de los cuatro casos (reconstruidos desde A07), rúbrica cerrada con elementos críticos, hoja de registro y criterios de decisión con umbrales propuestos para fijar y fechar antes de ejecutar. Nota en A07 que remite a B00 y exige una idea personal no confidencial |

Desacuerdos: ninguno de fondo. Matiz sobre B-CR-016: el error inflaba el conteo, así que su efecto era un falso FALLA; se corrige porque un conteo equivocado invalida la evidencia en cualquier dirección.

## Anexo · Tercera revisión sobre el PR #16 (B-CR-021 a B-CR-026)

B-CR-021 a B-CR-023 los encontró la revisión automática del PR; B-CR-024 a B-CR-026 los reprodujo Codex con pruebas sintéticas en PowerShell. Claude los validó y los reprodujo con CLIs falsos: el banco anterior y el corregido, contra el mismo CLI.

| ID | Hallazgo | Dictamen Claude | Evidencia | Corrección |
|---|---|---|---|---|
| B-CR-021 | El banco acumula resultados al reutilizar `-OutDir` | **CONFIRMED**, MINOR | `mock.js` agrega líneas a `server.jsonl` y el script no lo borraba: una segunda corrida inflaba los conteos y sobrescribía `resumen.json`. | El banco se niega a correr si `-OutDir` existe y no está vacía, y borra el log de cada escenario (`1a6a8c5`). |
| B-CR-022 | El modelo por omisión del banco puede diferir del adaptador | **CONFIRMED**, MINOR | El CLI tiene caminos de reenvío que dependen del modelo (fallback por `refusal`). | `-Model` es obligatorio y se registra; el PASA vale para el par versión y modelo (`4097d8a`). |
| B-CR-023 | Rúbrica del caso 4 de B00 contradictoria | **CONFIRMED**, MINOR | El encabezado pedía GO_WITH_CONDITIONS y 4.1 ★ aceptaba GO; G2 dependía de la lectura. | Encabezado «GO o GO_WITH_CONDITIONS» y G2 remite al encabezado (`4097d8a`). |
| B-CR-024 | `ok` acepta un `result` sin `is_error` | **CONFIRMED**, MINOR | CLI falso que emite `{"type":"result","result":"OK"}`: antes PASA_TIMEOUT_REDUCIDO, ahora FALLA. | `is_error` es obligatorio y booleano en todos los escenarios. |
| B-CR-025 | El control positivo puede intentar salidas y dar PASA | **CONFIRMED**, MINOR | CLI falso que, con `CLAUDE_CODE_MAX_RETRIES=2`, intenta salir por HTTPS: antes PASA_TIMEOUT_REDUCIDO, ahora INCONCLUSO. | El control exige 0 salidas al proxy. |
| B-CR-026 | Un timeout mayor que 300 s da PASA | **CONFIRMED**, MINOR | CLI falso correcto con `-TimeoutSeconds 301`: antes PASA, ahora PASA_TIMEOUT_AMPLIADO, que no habilita. | Solo 300 s da PASA. |

Comprobación con el CLI real 2.1.355 tras la corrección: los nueve escenarios con 1 petición, 0 salidas y terminación OK, y el control con 3 peticiones (veredicto PASA_TIMEOUT_REDUCIDO por el timeout corto de la prueba).
