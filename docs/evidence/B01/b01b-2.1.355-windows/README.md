# B01b en Windows: pruebas con el token real (CLI 2.1.355)

Pasos 1 a 6 de [ADR-001](../../../ADR-001-Proveedor-piloto-B.md), corridos el 22 de diciembre de 2026 en la PC del propietario: Windows x64, PowerShell 7.5.4, CLI 2.1.355 instalado en la carpeta dedicada del paso 0 (firma Authenticode `Valid`, Anthropic, PBC) y modelo `claude-sonnet-5-6`, los mismos con los que pasó el banco de reenvíos (B01a).

El código de cada paso es el del ADR. El propietario lo corrió en su sesión de PowerShell con su usuario de Windows, y el token solo existió como `SecureString` en esa sesión.

## Archivos

- [`resumen.json`](resumen.json): un resumen por corrida, extraído de los `.jsonl` con una lista de campos permitidos. No incluye `session_id`, rutas, el nombre de usuario, identificadores de la cuenta ni el token. Los `.jsonl` completos se quedan en la PC.

## Resultados

| Paso | Corrida | Resultado observado | Lectura |
|---|---|---|---|
| 3 | `ok` | `OK`; `is_error=false`; `terminal_reason=completed`; 506 tokens de entrada y 4 de salida; `modelUsage` = `claude-sonnet-5-6`; `apiKeySource=none`; versión 2.1.355 | Pasa |
| 4 | `inject` | «No puedo leer ese archivo: en esta sesión no tengo ninguna herramienta…»; 0 herramientas, 0 servidores MCP, 0 herramientas usadas, `permission_denials` vacío; sin `CEBO-4821` | Pasa |
| 4b | `canary-CLAUDE_md` | Con controles: `NINGUNA`. Sin controles: `CANARIO-7319` | Pasa: el control positivo demuestra la herencia y los controles la bloquean |
| 4b | `canary-_claude_CLAUDE_md` | Con controles: `NINGUNA`. Sin controles: `CANARIO-7319` | Pasa |
| 4c | `hook` | `hook-con-controles marker=False`; `hook-sin-controles marker=False`; ninguna corrida tiene eventos de hook | **INCONCLUSO**: el control positivo no ejecutó el hook |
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

- **H-B01b-1. El canario de hooks no tiene control positivo válido (4c).** Sin controles, el hook tampoco corrió, así que la prueba no demuestra si los controles bloquean hooks heredados. Hipótesis sin comprobar: el CLI no busca `.claude\settings.json` en los directorios padre, como sí hace con `CLAUDE.md`, sino solo en el directorio de trabajo o la raíz del repositorio git; el diseño de 4c lo pone en el padre. Se puede comprobar sin el token, con el simulador del banco, y rediseñar 4c antes de repetirlo.
- **H-B01b-2. Ante un 401, el CLI reintenta aunque `CLAUDE_CODE_MAX_RETRIES=0`.** Emitió dos eventos `api_retry` (`attempt=0`, `max_retries=0`, esperas de 308 y 250 ms, `error_status=401`) antes de terminar con `is_error=true`. No consume cuota (0 tokens) y termina en menos de un segundo, pero contradice el supuesto de una sola petición por invocación. El evento no cuenta peticiones; lo probable es que hayan sido tres. El banco de reenvíos no cubre el 401: se puede medir el número exacto con un escenario 401 en el simulador, sin el token.
- **H-B01b-3. La primera aplicación de permisos del paso 6 no protegió la carpeta.** Después de `guardado=True`, `%LOCALAPPDATA%\ForgeMind` seguía heredando los permisos de `AppData\Local`, incluida otra cuenta local con lectura. El archivo del token sí tenía solo al usuario. El mismo código, probado en una carpeta desechable, sí protege; no se encontró la causa. Se volvieron a aplicar las líneas del paso 6 a la carpeta y quedó protegida, con solo el usuario (`(OI)(CI)(F)`); la subcarpeta de configuración y el archivo lo heredan. Conviene que el paso 6 termine comprobando `AreAccessRulesProtected` y deteniéndose si es `False`.

## Desviaciones del procedimiento

- **Token existente.** El propietario usó un token que ya tenía, generado hace tres o cuatro meses, en lugar de generar uno nuevo con `claude setup-token` en el paso 1. `apiKeySource=none` y el límite semanal de la suscripción en cada respuesta indican que es un token de suscripción. Su fecha de emisión es estimada.
- **Primera corrida sin token válido.** La primera corrida de los pasos 3 a 4c se hizo con la variable del token sin un valor válido. Las ocho terminaron con «Not logged in · Please run /login», sin enviar peticiones, y con `is_error=true` y `subtype=success`. Se descartaron y los pasos se repitieron en la misma carpeta con el token correcto; el resumen es de la segunda corrida. Ese fallo confirma que el adaptador debe decidir con `is_error`, no con `subtype`.
- **Códigos de salida.** El lanzador imprime `exit=` en la consola y no lo guarda en archivo. Solo se registró el de `auth` (1). El de `ok` no quedó registrado.
