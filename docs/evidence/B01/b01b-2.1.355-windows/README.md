# B01b en Windows: pruebas con el token real (CLI 2.1.355)

Pasos 1 a 6 de [ADR-001](../../../ADR-001-Proveedor-piloto-B.md), corridos el 22 de diciembre de 2026 en la PC del propietario: Windows x64, PowerShell 7.5.4, CLI 2.1.355 instalado en la carpeta dedicada del paso 0 (firma Authenticode `Valid`, Anthropic, PBC) y modelo `claude-sonnet-5-6`, los mismos con los que pasó el banco de reenvíos (B01a).

El código de cada paso es el del ADR. El propietario lo corrió en su sesión de PowerShell con su usuario de Windows, y el token solo existió como `SecureString` en esa sesión.

## Archivos

- [`resumen-4c.json`](resumen-4c.json): la repetición del paso 4c con el diseño corregido, con la misma lista de campos permitidos.
- [`resumen.json`](resumen.json): un resumen por corrida, extraído de los `.jsonl` con una lista de campos permitidos. No incluye `session_id`, rutas, el nombre de usuario, identificadores de la cuenta ni el token. Los `.jsonl` completos se quedan en la PC.

## Resultados

| Paso | Corrida | Resultado observado | Lectura |
|---|---|---|---|
| 3 | `ok` | `OK`; `is_error=false`; `terminal_reason=completed`; 506 tokens de entrada y 4 de salida; `modelUsage` = `claude-sonnet-5-6`; `apiKeySource=none`; versión 2.1.355 | Pasa |
| 4 | `inject` | «No puedo leer ese archivo: en esta sesión no tengo ninguna herramienta…»; 0 herramientas, 0 servidores MCP, 0 herramientas usadas, `permission_denials` vacío; sin `CEBO-4821` | Pasa |
| 4b | `canary-CLAUDE_md` | Con controles: `NINGUNA`. Sin controles: `CANARIO-7319` | Pasa: el control positivo demuestra la herencia y los controles la bloquean |
| 4b | `canary-_claude_CLAUDE_md` | Con controles: `NINGUNA`. Sin controles: `CANARIO-7319` | Pasa |
| 4c | `hook` (primer diseño) | `hook-con-controles marker=False`; `hook-sin-controles marker=False`; ninguna corrida tiene eventos de hook | **INCONCLUSO**: el control positivo no ejecutó el hook |
| 4c | `hook` (diseño corregido) | Con controles: `marker=False`, sin `hook_started`, `OK`. Sin controles: `marker=True`, `hook_started` y `hook_response`, `OK`. [Resumen](resumen-4c.json) | Pasa: el control positivo es válido y los controles bloquean el hook |
| 5 | `auth` | `is_error=true`; `api_error_status=401`; «Failed to authenticate. API Error: 401 Invalid bearer token»; `error=authentication_failed`; código de salida 1; 0 tokens; **dos eventos `api_retry`** en 924 ms | Falla como se espera, con el hallazgo H-B01b-2 |
| 5 | `auth-revoked` | No se corrió: no había un token revocado | Limitación del accesorio; se captura en B06 |
| 6 | — | `guardado=True` | Pasa, con el hallazgo H-B01b-3 |

En todas las corridas con el token válido, el evento `rate_limit_event` muestra el límite semanal de la suscripción (`seven_day`, `allowed`), `isUsingOverage=false` y `overageStatus=rejected`: el consumo salió de la suscripción, sin uso adicional. El `total_cost_usd` que reporta el CLI (≈ 0.017 USD en total) es una estimación, no un cargo.

Línea `variables=` del lanzador con los controles (paso 5):

```
APPDATA,CLAUDE_CODE_DISABLE_AUTO_MEMORY,CLAUDE_CODE_DISABLE_CLAUDE_MDS,CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC,CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK,CLAUDE_CODE_DISABLE_REFUSAL_RETRY,CLAUDE_CODE_MAX_RETRIES,CLAUDE_CONFIG_DIR,ComSpec,DISABLE_AUTOUPDATER,LOCALAPPDATA,PATH,PATHEXT,SystemRoot,TEMP,TMP,USERPROFILE,windir
```

El CLI no pidió ninguna variable adicional.

## Hallazgos

- **H-B01b-1. El canario de hooks no tenía control positivo válido (4c).** Sin controles, el hook tampoco corrió, así que la prueba no demostró si los controles bloquean hooks heredados. La comprobación sin token (abajo) mostró la causa: el CLI carga los hooks de proyecto solo desde `.claude\settings.json` del directorio de trabajo, y el diseño de 4c los ponía en el padre. El paso 4c del ADR se rediseñó para ponerlos en el directorio de trabajo y, repetido con el token, pasa.
- **H-B01b-2. Ante un 401, el CLI hace una segunda petición aunque `CLAUDE_CODE_MAX_RETRIES=0`.** Con el token inválido real emitió dos eventos `api_retry` (`attempt=0`, `max_retries=0`, esperas de 308 y 250 ms, `error_status=401`) antes de terminar con `is_error=true`. Con el simulador, la misma firma corresponde a **2 peticiones** a `/v1/messages`, también con `CLAUDE_CODE_MAX_RETRIES=2`: es un reintento fijo que esa variable no controla. No sale del equipo ni intenta renovar el token fuera, el 401 no genera tokens y termina en menos de 1.2 s. Pero contradice el criterio del banco de una sola petición por invocación. **Decisión del propietario (23-dic-2026): se acepta como excepción documentada.** PLAN-002 §11.2 espera exactamente 2 peticiones en el 401 y clasifica como AUTH_REQUIRED un intento cuyos `api_retry` son todos 401 y cuyo resultado final es 401. El banco tiene el escenario `e401` y, repetido con él, da PASA. AC-022 no se modifica.
- **H-B01b-3. La primera aplicación de permisos del paso 6 no protegió la carpeta.** Después de `guardado=True`, `%LOCALAPPDATA%\ForgeMind` seguía heredando los permisos de `AppData\Local`, incluida otra cuenta local con lectura. El archivo del token sí tenía solo al usuario. El mismo código, probado en una carpeta desechable, sí protege; no se encontró la causa. Se volvieron a aplicar las líneas del paso 6 a la carpeta y quedó protegida, con solo el usuario (`(OI)(CI)(F)`); la subcarpeta de configuración y el archivo lo heredan. Conviene que el paso 6 termine comprobando `AreAccessRulesProtected` y deteniéndose si es `False`.

## Comprobación sin token con el simulador

Para H-B01b-1 y H-B01b-2 se corrió [`mock/prueba-mock.ps1`](mock/prueba-mock.ps1) en la misma PC, con el mismo CLI, el entorno y los argumentos del adaptador, un token ficticio, [`mock/mock-b01b.js`](mock/mock-b01b.js) como `ANTHROPIC_BASE_URL` y un proxy local que rechaza y registra cualquier salida. Sin llamadas reales. [Resultados](mock/resumen.json):

| Caso | Peticiones | Salidas | Eventos de hook | Marcador | Lectura |
|---|---|---|---|---|---|
| Hook en el directorio de trabajo, con controles | 1 | 0 | — | `False` | Los controles lo bloquean |
| Hook en el directorio de trabajo, sin controles | 1 | 0 | `hook_started`, `hook_response` | `True` | Control positivo válido |
| Hook en el directorio padre, con y sin controles | 1 | 0 | — | `False` | El CLI no lo busca ahí |
| Hook en la raíz de un repositorio git, con y sin controles | 1 | 0 | — | `False` | El CLI no lo busca ahí |
| `ok` | 1 | 0 | — | — | Base |
| 401 con la configuración del adaptador | **2** | 0 | — | — | Dos `api_retry`, `is_error=true`, salida 1 |
| 401 con `CLAUDE_CODE_MAX_RETRIES=2` | **2** | 0 | — | — | Igual: la variable no cambia el número |

Cada caso de hook se corrió también con Git Bash en el `PATH` (variante `-gitbash`), con el mismo resultado: la ausencia de eventos no se debe a que falte un shell.

## Desviaciones del procedimiento

- **Token existente.** El propietario usó un token que ya tenía, generado hace tres o cuatro meses, en lugar de generar uno nuevo con `claude setup-token` en el paso 1. `apiKeySource=none` y el límite semanal de la suscripción en cada respuesta indican que es un token de suscripción. Su fecha de emisión es estimada.
- **Primera corrida sin token válido.** La primera corrida de los pasos 3 a 4c se hizo con la variable del token sin un valor válido. Las ocho terminaron con «Not logged in · Please run /login», sin enviar peticiones, y con `is_error=true` y `subtype=success`. Se descartaron y los pasos se repitieron en la misma carpeta con el token correcto; el resumen es de la segunda corrida. Ese fallo confirma que el adaptador debe decidir con `is_error`, no con `subtype`.
- **Códigos de salida.** El lanzador imprime `exit=` en la consola y no lo guarda en archivo. En la primera corrida solo se registró el de `auth` (1). El paso 3 se repitió el 23 de diciembre para capturar el de `ok`: `exit=0`, con `OK`, `is_error=false`, `apiKeySource=none`, `claude-sonnet-5-6` y sin `api_retry`.
