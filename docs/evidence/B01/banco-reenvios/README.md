# Banco de reenvíos de Claude Code CLI

Puerta por versión del CLI de PLAN-002 §11.2 y ADR-001, paso 0. Comprueba que, con el entorno exacto del adaptador, el CLI envía **exactamente una** petición de inferencia en cada escenario de fallo. No usa credenciales reales ni sale del equipo: el token es ficticio, `ANTHROPIC_BASE_URL` apunta a `mock.js` y el proxy local rechaza y registra cualquier salida.

## Uso

Requiere Node.js y PowerShell 7.3 o posterior. En la PC del Worker, con la instalación dedicada del CLI:

```powershell
pwsh -File Invoke-BancoReenvios.ps1 -Claude C:\ForgeMind\cli\<versión>\claude.exe -OutDir C:\ForgeMindWork\banco-<versión>
```

Prueba negativa, para comprobar que el banco detecta el problema:

```powershell
pwsh -File Invoke-BancoReenvios.ps1 -Claude C:\ForgeMind\cli\<versión>\claude.exe -OmitirVariables CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK,CLAUDE_CODE_DISABLE_REFUSAL_RETRY
```

| Escenario | Qué hace el simulador |
|---|---|
| `ok` | Respuesta válida |
| `reset` | Lee la solicitud y corta la conexión |
| `e429`, `e500`, `e529` | Responde ese código |
| `midstream` | 200 y corta el stream a mitad |
| `overload_stream` | 200 y un evento `overloaded_error` dentro del stream |
| `refusal` | 200 con `stop_reason: "refusal"` |
| `stall` | 200 y silencio. Lo termina el timeout duro, como en el adaptador |

Veredicto:

- **PASA:** 1 petición y 0 salidas en todos los escenarios, y el control positivo (`CLAUDE_CODE_MAX_RETRIES=2`) con más de una.
- **FALLA:** algún escenario con más de una petición o con salidas. La versión es NO_GO para el adaptador.
- **INCONCLUSO:** el control positivo no muestra reenvíos.

`resumen.json` registra la versión, el sistema operativo, las variables y los argumentos usados. Se archiva en `docs/evidence/B01/` por versión.

## Resultado de referencia (no sustituye la ejecución en Windows)

Linux, CLI 2.1.355, 22 de diciembre de 2026 (contrarrevisión de PLAN-002):

| Escenario | Con la configuración del adaptador | Sin `DISABLE_NONSTREAMING_FALLBACK` ni `DISABLE_REFUSAL_RETRY` |
|---|---|---|
| `ok`, `reset`, `e429`, `e500`, `e529`, `stall` | 1 | 1 |
| `midstream` | 1 | **2** (la segunda sin streaming) |
| `overload_stream` | 1 | **2** (la segunda sin streaming) |
| `refusal` | 1 | **2** |
| Control positivo `reset` y `midstream` con 2 reintentos | 3 | — |
| Veredicto | **PASA** | **FALLA** |

En ningún caso se emitió `system/api_retry` por los reenvíos sin streaming o por `refusal`, y `CLAUDE_CODE_MAX_RETRIES=0` no los evitó. El escenario `stall` no terminó por sí solo: el timeout duro del adaptador es indispensable.
