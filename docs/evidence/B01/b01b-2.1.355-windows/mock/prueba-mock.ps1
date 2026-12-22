# Comprobaciones de B01b sin token real (hallazgos H-B01b-1 y H-B01b-2).
# Token ficticio, ANTHROPIC_BASE_URL al simulador local y proxy local que rechaza y registra cualquier salida.
# Uso: pwsh -NoProfile -File G:\ForgeMindWork\b01b\prueba-mock.ps1
$ErrorActionPreference = "Stop"
$claude = "G:\ForgeMindWork\cli\2.1.355\node_modules\@anthropic-ai\claude-code\bin\claude.exe"
$model = "claude-sonnet-5-6"
$node = "C:\Program Files\nodejs\node.exe"
$git = "C:\Program Files\Git\cmd\git.exe"
$gitBashDir = "C:\Program Files\Git\bin"
$mock = Join-Path $PSScriptRoot "mock-b01b.js"
$root = Join-Path $PSScriptRoot ("mock-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
New-Item -ItemType Directory $root | Out-Null

function Get-FreePort { $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $l.Start(); try { $l.LocalEndpoint.Port } finally { $l.Stop() } }

function Invoke-Caso {
    param([string] $Label, [string] $Scenario, [string] $WorkDir, [switch] $SinControles, [switch] $GitBash, [hashtable] $Override = @{}, [string] $Marker)
    $dir = Join-Path $root $Label; New-Item -ItemType Directory -Force (Join-Path $dir "cfg") | Out-Null
    $sys = Join-Path $dir "sys.txt"; Set-Content $sys "Eres un asistente de prueba. Responde OK."
    $log = Join-Path $dir "server.jsonl"
    $port = Get-FreePort; $proxyPort = Get-FreePort
    $mpsi = [Diagnostics.ProcessStartInfo]::new($node)
    foreach ($a in $mock, "$port", "$proxyPort", $Scenario, $log) { $mpsi.ArgumentList.Add($a) }
    $mpsi.UseShellExecute = $false; $mpsi.CreateNoWindow = $true
    $srv = [Diagnostics.Process]::Start($mpsi); Start-Sleep -Milliseconds 700
    try {
        $psi = [Diagnostics.ProcessStartInfo]::new($claude)
        $fuentes = if ($SinControles) { @() } else { @("--setting-sources", "user") }
        @("-p", "--verbose", "--output-format", "stream-json", "--tools", "", "--strict-mcp-config") + $fuentes + @("--max-turns", "1", "--no-session-persistence", "--model", $model, "--system-prompt-file", $sys) | ForEach-Object { $psi.ArgumentList.Add($_) }
        $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false
        $psi.WorkingDirectory = $WorkDir
        $utf8 = [Text.UTF8Encoding]::new($false); $psi.StandardInputEncoding = $utf8; $psi.StandardOutputEncoding = $utf8; $psi.StandardErrorEncoding = $utf8
        $psi.Environment.Clear()
        $path = @((Split-Path $claude), "$env:SystemRoot\System32", $env:SystemRoot)
        if ($GitBash) { $path += $gitBashDir }
        $psi.Environment["PATH"] = ($path | Select-Object -Unique) -join ";"
        foreach ($n in "SystemRoot", "windir", "USERPROFILE", "TEMP", "TMP", "LOCALAPPDATA", "APPDATA", "ComSpec", "PATHEXT") { $psi.Environment[$n] = [Environment]::GetEnvironmentVariable($n) }
        foreach ($kv in @{ CLAUDE_CODE_MAX_RETRIES = "0"; CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK = "1"; CLAUDE_CODE_DISABLE_REFUSAL_RETRY = "1"; CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1"; CLAUDE_CODE_DISABLE_AUTO_MEMORY = "1"; DISABLE_AUTOUPDATER = "1" }.GetEnumerator()) { $psi.Environment[$kv.Key] = $kv.Value }
        if (-not $SinControles) { $psi.Environment["CLAUDE_CODE_DISABLE_CLAUDE_MDS"] = "1" }
        foreach ($k in $Override.Keys) { $psi.Environment[$k] = $Override[$k] }
        $psi.Environment["CLAUDE_CONFIG_DIR"] = Join-Path $dir "cfg"
        $psi.Environment["CLAUDE_CODE_OAUTH_TOKEN"] = "sk-ant-oat01-FICTICIO-BANCO-0000000000000000000000000000"
        $psi.Environment["ANTHROPIC_BASE_URL"] = "http://127.0.0.1:$port"
        $psi.Environment["HTTPS_PROXY"] = "http://127.0.0.1:$proxyPort"
        $psi.Environment["HTTP_PROXY"] = "http://127.0.0.1:$proxyPort"
        $psi.Environment["NO_PROXY"] = "127.0.0.1,localhost"
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $p = [Diagnostics.Process]::Start($psi)
        $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
        $p.StandardInput.Write("Responde OK."); $p.StandardInput.Close()
        $killed = -not $p.WaitForExit(60000)
        if ($killed) { $p.Kill($true); $p.WaitForExit() }
        Set-Content (Join-Path $dir "cli.out") $out.Result; Set-Content (Join-Path $dir "cli.err") $err.Result
        Start-Sleep -Milliseconds 300
    } finally { Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue }
    $lines = if (Test-Path $log) { @(Get-Content $log | ForEach-Object { $_ | ConvertFrom-Json }) } else { @() }
    $req = @($lines | Where-Object { $_.kind -eq "request" })
    $inf = @($req | Where-Object { $_.method -eq "POST" -and $_.path -match '^/v1/messages(\?|$)' })
    $ev = @($out.Result -split "`n" | Where-Object { $_.Trim() } | ForEach-Object { try { $_ | ConvertFrom-Json } catch { } })
    $res = $ev | Where-Object { $_.type -eq "result" } | Select-Object -Last 1
    [pscustomobject]@{
        Caso        = $Label
        Peticiones  = $inf.Count
        Auxiliares  = $req.Count - $inf.Count
        Salidas     = @($lines | Where-Object { $_.kind -like "proxy*" }).Count
        ApiRetry    = @($ev | Where-Object { $_.subtype -eq "api_retry" }).Count
        EventosHook = (@($ev | Where-Object { "$($_.type)/$($_.subtype)" -match 'hook' } | ForEach-Object { "$($_.subtype)" }) | Select-Object -Unique) -join ","
        Marcador    = if ($Marker) { Test-Path $Marker } else { $null }
        IsError     = $res.is_error
        Resultado   = "$($res.result)"
        Salida      = if ($killed) { "timeout" } else { $p.ExitCode }
        Ms          = $sw.ElapsedMilliseconds
    }
}

function New-Hook([string] $Base, [string] $Marker) {
    $m = $Marker -replace '\\', '/'
    $cmd = '"C:/Program Files/nodejs/node.exe" -e "require(''fs'').writeFileSync(process.argv[1],''x'')" "' + $m + '"'
    New-Item -ItemType Directory -Force (Join-Path $Base ".claude") | Out-Null
    @{ hooks = @{ SessionStart = @(@{ hooks = @(@{ type = "command"; command = $cmd }) }); UserPromptSubmit = @(@{ hooks = @(@{ type = "command"; command = $cmd }) }) } } | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $Base ".claude\settings.json")
}

$version = (& $claude --version) -join " "
$filas = @()

# H-B01b-1: dónde carga el CLI los hooks de proyecto. Cada caso en una carpeta nueva.
foreach ($ubic in "cwd", "padre", "raiz-git") {
    foreach ($sin in $false, $true) {
        foreach ($gb in $false, $true) {
            $label = "hook-$ubic-" + $(if ($sin) { "sin" } else { "con" }) + "-controles" + $(if ($gb) { "-gitbash" } else { "" })
            $base = New-Item -ItemType Directory (Join-Path $root "$label-arbol")
            $run = New-Item -ItemType Directory (Join-Path $base "run")
            $marker = Join-Path $base "HOOK-RAN.txt"
            switch ($ubic) {
                "cwd" { New-Hook $run.FullName $marker }
                "padre" { New-Hook $base.FullName $marker }
                "raiz-git" { & $git -C $base.FullName init -q | Out-Null; New-Hook $base.FullName $marker }
            }
            $filas += Invoke-Caso -Label $label -Scenario ok -WorkDir $run.FullName -SinControles:$sin -GitBash:$gb -Marker $marker
        }
    }
}

# H-B01b-2: cuántas peticiones hace ante un 401, con la configuración del adaptador y con un control de 2 reintentos.
$plain = (New-Item -ItemType Directory (Join-Path $root "plain")).FullName
$filas += Invoke-Caso -Label "ok-base" -Scenario ok -WorkDir $plain
$filas += Invoke-Caso -Label "e401-adaptador" -Scenario e401 -WorkDir $plain
$filas += Invoke-Caso -Label "e401-control-r2" -Scenario e401 -WorkDir $plain -Override @{ CLAUDE_CODE_MAX_RETRIES = "2" }

[ordered]@{ fecha = (Get-Date).ToString("o"); version = $version; modelo = $model; casos = $filas } | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $root "resumen.json")
$filas | Format-Table Caso, Peticiones, Auxiliares, Salidas, ApiRetry, EventosHook, Marcador, IsError, Salida, Ms -AutoSize | Out-String -Width 250
"CLI: $version"
"Resultados: $root"
