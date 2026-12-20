$ErrorActionPreference = 'Stop'
if (-not $env:LocalUsers__demo) { throw 'Falta LocalUsers__demo' }
$base = 'http://127.0.0.1:5168'
function Send-FactoryRequest($route,$body,$headers=@{}){
    $headers['Authorization'] = "Bearer $env:LocalUsers__demo"
    Invoke-RestMethod -Method Post -Uri "$base/api/$route" -Headers $headers -ContentType 'application/json' -Body ($body | ConvertTo-Json)
}
$p = Send-FactoryRequest 'projects' @{name='ForgeMind'}
$i = Send-FactoryRequest "projects/$($p.projectId)/ideas" @{name='Discovery';idea='Convertir una idea en una spec'}
$a = Send-FactoryRequest "ideas/$($i.ideaId)/analyses" @{revisionId=$i.revisionId;provider='Mock';teamEnabled=$true} @{'Idempotency-Key'=[guid]::NewGuid().ToString()}
$url = "$base/api/executions/$($a.executionId)"
Write-Output "Location $url"
Invoke-RestMethod -Uri $url -Headers @{Authorization="Bearer $env:LocalUsers__demo"}
