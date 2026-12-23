<#
.SYNOPSIS
  Banco de reenvíos de ForgeMind (PLAN-002 §11.2 y ADR-001, paso 0).

.DESCRIPTION
  Comprueba cuántas peticiones de inferencia envía Claude Code CLI en cada escenario de fallo,
  con el entorno exacto del adaptador. No usa credenciales reales ni sale del equipo:
  - el token es ficticio;
  - ANTHROPIC_BASE_URL apunta a un simulador local (mock.js) que cuenta cada petición;
  - HTTPS_PROXY y HTTP_PROXY apuntan a un proxy local que registra y rechaza cualquier salida.

  Criterio de la puerta, por escenario y con la configuración del adaptador:
  - exactamente 1 petición de inferencia (POST /v1/messages; count_tokens y otras rutas se cuentan aparte),
    salvo `e401`: exactamente 2. El CLI 2.1.355 repite una vez el 401 aunque CLAUDE_CODE_MAX_RETRIES=0, y las dos
    se rechazan sin generar (H-B01b-2, PLAN-002 §11.2). Si una versión hace otro número, el escenario falla;
  - 0 intentos de salida del equipo;
  - la terminación esperada: `ok` termina solo con código 0 y un evento `result` con is_error=false y "OK";
    los escenarios de error terminan solos con un evento `result` con is_error=true; `stall` lo termina el timeout duro.
  Un escenario que no termina como se espera falla, aunque haya enviado una sola petición: un CLI colgado
  podría reenviar después de que el banco lo mata.
  El campo is_error del evento `result` es obligatorio y booleano: si falta o no es booleano, el escenario falla.
  El control positivo (CLAUDE_CODE_MAX_RETRIES=2) debe terminar solo, mostrar más de 1 petición y 0 salidas al proxy; si no, INCONCLUSO.
  Solo el timeout del adaptador (300 s) puede dar PASA: con uno menor el veredicto máximo es PASA_TIMEOUT_REDUCIDO,
  y con uno mayor PASA_TIMEOUT_AMPLIADO. Ninguno de los dos habilita.

.PARAMETER Claude
  Ruta del ejecutable del CLI que usará el Worker (instalación dedicada con versión fija).

.PARAMETER Model
  Identificador exacto del modelo que fija el adaptador. Es obligatorio: el CLI tiene caminos de reenvío que dependen
  del modelo (por ejemplo, el fallback por refusal), así que el PASA vale para el par versión del CLI y modelo.

.PARAMETER OutDir
  Carpeta de resultados. Debe ser nueva o estar vacía: el banco se niega a reutilizar una corrida anterior.

.PARAMETER OmitirVariables
  Variables del adaptador que se quitan para la prueba negativa (por ejemplo CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK).
  Con ellas omitidas, el veredicto esperado en la versión 2.1.355 es FALLA.

.PARAMETER TimeoutSeconds
  Timeout duro por invocación. Al vencer se termina el árbol de procesos, como en el adaptador.
  Debe ser igual al timeout duro del adaptador (PLAN-002 §15: 300 s) para que el resultado sirva como puerta.

.EXAMPLE
  pwsh -File Invoke-BancoReenvios.ps1 -Claude C:\ForgeMind\cli\2.1.355\claude.exe -Model <modelo-fijado> -OutDir C:\ForgeMindWork\banco
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Claude,
    [Parameter(Mandatory)] [string] $Model,
    [string] $OutDir = (Join-Path ([IO.Path]::GetTempPath()) ("forgemind-banco-" + [guid]::NewGuid())),
    [int] $TimeoutSeconds = 300,
    # Solo para demostrar que el banco detecta el problema: quita variables de supresión del entorno.
    [string[]] $OmitirVariables = @()
)
$ErrorActionPreference = "Stop"
$AdapterTimeoutSeconds = 300   # PLAN-002 §15, «Tiempo por envío»
$mock = Join-Path $PSScriptRoot "mock.js"
$node = (Get-Command node).Source
$claudePath = (Resolve-Path $Claude).Path
# Cada corrida necesita una carpeta nueva: el simulador agrega líneas al log, y una corrida anterior
# inflaría los conteos y sobrescribiría su resumen.json.
if ((Test-Path $OutDir) -and (Get-ChildItem -Force $OutDir | Select-Object -First 1)) {
    throw "La carpeta de resultados ya existe y no está vacía: $OutDir. Usa una carpeta nueva para cada corrida."
}
New-Item -ItemType Directory -Force $OutDir | Out-Null

# Argumentos y variables del adaptador (PLAN-002 §11.2), los mismos que usa el Worker. El banco solo agrega el token ficticio, la URL del simulador y el proxy.
$adapterEnv = [ordered]@{
    CLAUDE_CODE_MAX_RETRIES                 = "0"
    CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK = "1"
    CLAUDE_CODE_DISABLE_REFUSAL_RETRY       = "1"
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1"
    CLAUDE_CODE_DISABLE_CLAUDE_MDS          = "1"
    CLAUDE_CODE_DISABLE_AUTO_MEMORY         = "1"
    DISABLE_AUTOUPDATER                     = "1"
}
foreach ($v in ($OmitirVariables -split ",")) { if ($v) { $adapterEnv.Remove($v.Trim()) } }
$adapterArgs = @("-p", "--verbose", "--output-format", "stream-json", "--tools", "", "--strict-mcp-config",
    "--setting-sources", "user", "--max-turns", "1", "--no-session-persistence", "--model", $Model)

function Get-FreePort {
    $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $l.Start()
    try { $l.LocalEndpoint.Port } finally { $l.Stop() }
}

function Invoke-Escenario([string] $scenario, [hashtable] $override, [string] $label) {
    $dir = Join-Path $OutDir $label
    New-Item -ItemType Directory -Force (Join-Path $dir "cfg"), (Join-Path $dir "work") | Out-Null
    Set-Content (Join-Path $dir "sys.txt") "Eres un asistente de prueba. Responde OK."
    $log = Join-Path $dir "server.jsonl"
    Remove-Item -Force $log -ErrorAction SilentlyContinue
    $port = Get-FreePort; $proxyPort = Get-FreePort
    $mpsi = [Diagnostics.ProcessStartInfo]::new($node)
    foreach ($a in $mock, "$port", "$proxyPort", $scenario, $log) { $mpsi.ArgumentList.Add($a) }
    $mpsi.UseShellExecute = $false; $mpsi.CreateNoWindow = $true
    $srv = [Diagnostics.Process]::Start($mpsi)
    Start-Sleep -Milliseconds 700
    try {
        $psi = [Diagnostics.ProcessStartInfo]::new($claudePath)
        foreach ($a in $adapterArgs + @("--system-prompt-file", (Join-Path $dir "sys.txt"))) { $psi.ArgumentList.Add($a) }
        $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.WorkingDirectory = Join-Path $dir "work"
        $utf8 = [Text.UTF8Encoding]::new($false); $psi.StandardInputEncoding = $utf8; $psi.StandardOutputEncoding = $utf8; $psi.StandardErrorEncoding = $utf8
        $psi.Environment.Clear()
        if ($IsWindows) {
            $minPath = @((Split-Path $claudePath), "$env:SystemRoot\System32", $env:SystemRoot) | Select-Object -Unique
            $psi.Environment["PATH"] = $minPath -join ";"
            foreach ($n in "SystemRoot", "windir", "USERPROFILE", "TEMP", "TMP", "LOCALAPPDATA", "APPDATA", "ComSpec", "PATHEXT") {
                $psi.Environment[$n] = [Environment]::GetEnvironmentVariable($n)
            }
        } else {
            $psi.Environment["PATH"] = "$(Split-Path $claudePath):/usr/bin:/bin"
            $psi.Environment["HOME"] = Join-Path $dir "cfg"
        }
        foreach ($k in $adapterEnv.Keys) { $psi.Environment[$k] = $adapterEnv[$k] }
        foreach ($k in $override.Keys) { $psi.Environment[$k] = $override[$k] }
        $psi.Environment["CLAUDE_CONFIG_DIR"] = Join-Path $dir "cfg"
        $psi.Environment["CLAUDE_CODE_OAUTH_TOKEN"] = "sk-ant-oat01-FICTICIO-BANCO-0000000000000000000000000000"
        $psi.Environment["ANTHROPIC_BASE_URL"] = "http://127.0.0.1:$port"
        $psi.Environment["HTTPS_PROXY"] = "http://127.0.0.1:$proxyPort"
        $psi.Environment["HTTP_PROXY"] = "http://127.0.0.1:$proxyPort"
        $psi.Environment["NO_PROXY"] = "127.0.0.1,localhost"

        $sw = [Diagnostics.Stopwatch]::StartNew()
        $p = [Diagnostics.Process]::Start($psi)
        $stdout = $p.StandardOutput.ReadToEndAsync(); $stderr = $p.StandardError.ReadToEndAsync()
        $p.StandardInput.Write("Responde OK."); $p.StandardInput.Close()
        $killed = -not $p.WaitForExit($TimeoutSeconds * 1000)
        if ($killed) { $p.Kill($true); $p.WaitForExit() }
        Set-Content (Join-Path $dir "cli.out") $stdout.Result
        Set-Content (Join-Path $dir "cli.err") $stderr.Result
        Start-Sleep -Milliseconds 300
    } finally {
        Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue
    }
    $lines = if (Test-Path $log) { Get-Content $log | ForEach-Object { $_ | ConvertFrom-Json } } else { @() }
    $all = @($lines | Where-Object { $_.kind -eq "request" })
    # Solo cuenta como inferencia POST /v1/messages (con o sin query). count_tokens y otras rutas son auxiliares.
    $requests = @($all | Where-Object { $_.method -eq "POST" -and $_.path -match '^/v1/messages(\?|$)' })
    $result = $null
    foreach ($l in ($stdout.Result -split "`n")) {
        if ($l -match '"type"\s*:\s*"result"') { try { $result = $l | ConvertFrom-Json } catch { } }
    }
    $terminacion = switch ($scenario) {
        "stall" { if ($killed) { "OK" } else { "termino-sin-timeout" } }
        "ok" {
            if ($killed) { "colgado" } elseif ($p.ExitCode -ne 0) { "salida-$($p.ExitCode)" }
            elseif (-not $result) { "sin-result" }
            elseif (-not ($result.PSObject.Properties["is_error"] -and $result.is_error -is [bool])) { "sin-is_error" }
            elseif ($result.is_error) { "is_error" }
            elseif ("$($result.result)".Trim() -ne "OK") { "texto-inesperado" } else { "OK" }
        }
        default {
            if ($killed) { "colgado" } elseif (-not $result) { "sin-result" }
            elseif (-not ($result.PSObject.Properties["is_error"] -and $result.is_error -is [bool])) { "sin-is_error" }
            elseif (-not $result.is_error) { "is_error-false" } else { "OK" }
        }
    }
    [pscustomobject]@{
        Caso        = $label
        Peticiones  = $requests.Count
        Auxiliares  = $all.Count - $requests.Count
        NoStreaming = @($requests | Where-Object { $_.stream -eq $false }).Count
        ApiRetry    = ([regex]::Matches($stdout.Result, '"subtype":"api_retry"')).Count
        Salidas     = @($lines | Where-Object { $_.kind -like "proxy*" }).Count
        Terminacion = $terminacion
        Salida      = if ($killed) { "timeout" } else { $p.ExitCode }
        Ms          = $sw.ElapsedMilliseconds
    }
}

$version = (& $claudePath --version) -join " "
$escenarios = "ok", "reset", "e401", "e429", "e500", "e529", "midstream", "overload_stream", "refusal", "stall"
# Peticiones de inferencia esperadas por escenario. Solo el 401 tiene excepción (H-B01b-2).
$esperadas = @{ e401 = 2 }
$resultados = foreach ($s in $escenarios) { Invoke-Escenario $s @{} $s }
$control = foreach ($s in "reset", "midstream") { Invoke-Escenario $s @{ CLAUDE_CODE_MAX_RETRIES = "2" } "$s-control-r2" }

$adapterOk = -not ($resultados | Where-Object { $_.Peticiones -ne $(if ($esperadas.ContainsKey($_.Caso)) { $esperadas[$_.Caso] } else { 1 }) -or $_.Salidas -ne 0 -or $_.Terminacion -ne "OK" })
$controlOk = -not ($control | Where-Object { $_.Peticiones -le 1 -or $_.Salidas -ne 0 -or $_.Terminacion -ne "OK" })
$veredicto = if (-not $adapterOk) { "FALLA" } elseif (-not $controlOk) { "INCONCLUSO" }
    elseif ($TimeoutSeconds -lt $AdapterTimeoutSeconds) { "PASA_TIMEOUT_REDUCIDO" }
    elseif ($TimeoutSeconds -gt $AdapterTimeoutSeconds) { "PASA_TIMEOUT_AMPLIADO" } else { "PASA" }

$resumen = [ordered]@{
    fecha = (Get-Date).ToString("o"); version = $version; modelo = $Model; so = [Environment]::OSVersion.VersionString
    timeoutSegundos = $TimeoutSeconds; timeoutAdaptador = $AdapterTimeoutSeconds
    variables = $adapterEnv; argumentos = $adapterArgs; veredicto = $veredicto
    escenarios = $resultados; control = $control
}
$resumen | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $OutDir "resumen.json")
$resultados + $control | Format-Table -AutoSize | Out-String | Write-Host
Write-Host "CLI: $version"
Write-Host "Veredicto: $veredicto  (resultados en $OutDir)"
if ($veredicto -ne "PASA") { exit 1 }
