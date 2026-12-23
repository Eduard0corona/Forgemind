# Banco de reenvíos de Claude Code CLI

Puerta por versión del CLI de PLAN-002 §11.2 y ADR-001, paso 0. Comprueba que, con el entorno exacto del adaptador, el CLI envía **exactamente una** petición de inferencia en cada escenario de fallo, salvo en `e401`, que exige exactamente dos (PLAN-002 §11.2, H-B01b-2). No usa credenciales reales ni sale del equipo: el token es ficticio, `ANTHROPIC_BASE_URL` apunta a `mock.js` y el proxy local rechaza y registra cualquier salida.

## Uso

Requiere Node.js y PowerShell 7.3 o posterior. En la PC del Worker, con la instalación dedicada del CLI:

```powershell
pwsh -File Invoke-BancoReenvios.ps1 -Claude G:\ForgeMindWork\cli\<versión>\node_modules\@anthropic-ai\claude-code\bin\claude.exe -Model <modelo-fijado> -OutDir G:\ForgeMindWork\banco-<versión>
```

Prueba negativa, para comprobar que el banco detecta el problema:

```powershell
pwsh -File Invoke-BancoReenvios.ps1 -Claude G:\ForgeMindWork\cli\<versión>\node_modules\@anthropic-ai\claude-code\bin\claude.exe -Model <modelo-fijado> -OmitirVariables CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK,CLAUDE_CODE_DISABLE_REFUSAL_RETRY
```

| Escenario | Qué hace el simulador |
|---|---|
| `ok` | Respuesta válida |
| `reset` | Lee la solicitud y corta la conexión |
| `e401` | Responde 401 `authentication_error` |
| `e429`, `e500`, `e529` | Responde ese código |
| `midstream` | 200 y corta el stream a mitad |
| `overload_stream` | 200 y un evento `overloaded_error` dentro del stream |
| `refusal` | 200 con `stop_reason: "refusal"` |
| `stall` | 200 y silencio. Lo termina el timeout duro, como en el adaptador |

Criterio por escenario (B-CR-015 y B-CR-016):

- exactamente una petición de inferencia (`POST /v1/messages`), salvo `e401`: exactamente dos (excepción del 401 de PLAN-002 §11.2, H-B01b-2). `count_tokens` y otras rutas se registran en la columna `Auxiliares` y no cuentan;
- ninguna salida del equipo;
- la terminación esperada: `ok` termina solo con código 0 y un evento `result` con `is_error=false` y «OK»; los escenarios de error terminan solos con un evento `result` con `is_error=true`; `stall` lo termina el timeout duro. `is_error` es obligatorio y booleano: si falta, el escenario falla. Un CLI colgado falla aunque haya enviado una sola vez, porque podría reenviar después de que el banco lo mata.

Veredicto:

- **PASA:** todos los escenarios cumplen, el control positivo (`CLAUDE_CODE_MAX_RETRIES=2`) termina solo con más de una petición y el timeout es el del adaptador (300 s). Tarda unos seis minutos.
- **FALLA:** algún escenario no cumple. La versión es NO_GO para el adaptador.
- **INCONCLUSO:** el control positivo no muestra reenvíos, no termina solo o intenta salir por el proxy.
- **PASA_TIMEOUT_REDUCIDO:** cumple, pero con `-TimeoutSeconds` menor que 300. Sirve para pruebas rápidas; no habilita.
- **PASA_TIMEOUT_AMPLIADO:** cumple, pero con `-TimeoutSeconds` mayor que 300, que no es el contrato del adaptador; no habilita.

El banco usa los argumentos y el formato de salida del adaptador (`--verbose --output-format stream-json`, PLAN-002 §11.2). Si el adaptador cambia de formato o de argumentos, el banco se cambia en el mismo PR (B-CR-017).

`-Model` es obligatorio y debe ser el modelo fijado del adaptador: el CLI tiene caminos de reenvío que dependen del modelo, así que el PASA vale para el par versión del CLI y modelo. Cambiar cualquiera de los dos exige repetir el banco.

`resumen.json` registra la versión, el modelo, el sistema operativo, las variables y los argumentos usados. Se archiva junto al banco, en una carpeta por versión y sistema operativo (por ejemplo `resultados-2.1.355-windows/`).

## Resultado en Windows (B01a)

Windows 10.0.26300, CLI 2.1.355 instalado con npm en una carpeta propia, modelo `claude-sonnet-5-6`, PowerShell 7.5.4, timeout de 300 s, 22 de diciembre de 2026. Resúmenes: [`adaptador.json`](resultados-2.1.355-windows/adaptador.json) y [`negativa.json`](resultados-2.1.355-windows/negativa.json).

| Escenario | Con la configuración del adaptador | Sin `DISABLE_NONSTREAMING_FALLBACK` ni `DISABLE_REFUSAL_RETRY` |
|---|---|---|
| `ok`, `reset`, `e429`, `e500`, `e529` | 1 | 1 |
| `midstream` | 1 | **2** (la segunda sin streaming) |
| `overload_stream` | 1 | **2** (la segunda sin streaming) |
| `refusal` | 1 | **2** |
| `stall` con el timeout de 300 s | 1 (lo termina el timeout) | 1 |
| Control positivo `reset` y `midstream` con 2 reintentos | 3 y 3 | 3 y 4 |
| Salidas al proxy, en todos los escenarios | 0 | 0 |
| Veredicto | **PASA** | **FALLA** |

Coincide con el resultado de Linux.

El 22 de diciembre de 2026 a las 17:35, hora local (23 de diciembre en UTC), se agregó el escenario `e401` (H-B01b-2) y se repitió el banco con la configuración del adaptador. Se usaron `mock.js` e `Invoke-BancoReenvios.ps1` del commit `72e327a`, descargados en la PC con `gh api` y verificados por SHA-256 (`0765b561…` y `b4146193…`). Resultado: **PASA**, con `e401` en 2 peticiones (dos `api_retry`, `is_error=true`, 0 salidas) y el resto de los escenarios y los controles igual que en la tabla. Resumen: [`adaptador-e401.json`](resultados-2.1.355-windows/adaptador-e401.json). La prueba negativa no se repitió: el 401 no depende de las dos variables que omite.

Los JSON se reescribieron con sangría desde los `resumen.json` originales, sin cambiar valores; no contienen rutas, usuario ni credenciales.

## Resultado de referencia en Linux

Linux, CLI 2.1.355, 22 de diciembre de 2026, con los criterios de terminación y de conteo corregidos (B-CR-015 y B-CR-016). En todos los escenarios la terminación fue la esperada:

| Escenario | Con la configuración del adaptador | Sin `DISABLE_NONSTREAMING_FALLBACK` ni `DISABLE_REFUSAL_RETRY` |
|---|---|---|
| `ok`, `reset`, `e429`, `e500`, `e529`, `stall` | 1 | 1 |
| `midstream` | 1 | **2** (la segunda sin streaming) |
| `overload_stream` | 1 | **2** (la segunda sin streaming) |
| `refusal` | 1 | **2** |
| Control positivo `reset` y `midstream` con 2 reintentos | 3 | — |
| `stall` con el timeout de 300 s | 1 (no reenvía antes del timeout) | 1 |
| Veredicto | **PASA** | **FALLA** |

En ningún caso se emitió `system/api_retry` por los reenvíos sin streaming o por `refusal`, y `CLAUDE_CODE_MAX_RETRIES=0` no los evitó. El escenario `stall` no terminó por sí solo: el timeout duro del adaptador es indispensable.

El criterio de terminación se probó con un CLI falso que envía una vez y se cuelga: antes de la corrección el banco daba PASA; ahora da FALLA. Con un CLI falso que además llama a `count_tokens`, la petición auxiliar ya no se cuenta como inferencia.
