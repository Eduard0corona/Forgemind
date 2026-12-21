$ErrorActionPreference = 'Stop'
if (-not $env:FORGEMIND_DEMO_TOKEN) { throw 'Falta FORGEMIND_DEMO_TOKEN' }
$base = 'http://127.0.0.1:5168'
function Send-FactoryRequest($route,$body,$headers=@{}){
    $headers['Authorization'] = "Bearer $env:FORGEMIND_DEMO_TOKEN"
    Invoke-RestMethod -Method Post -Uri "$base/api/$route" -Headers $headers -ContentType 'application/json' -Body ($body | ConvertTo-Json -Depth 5)
}
$p = Send-FactoryRequest 'projects' @{name='ForgeMind'}
$i = Send-FactoryRequest "projects/$($p.projectId)/ideas" @{
    name='Discovery'
    idea='Convertir una idea en una spec'
    discovery=@{actor='Desarrollador';action='preparar la spec';successMetric='Reducir omisiones';requiredCloud='Azure';proposedCloud='AWS'}
}
$a = Send-FactoryRequest "ideas/$($i.ideaId)/analyses" @{revisionId=$i.revisionId;provider='Mock';teamEnabled=$true} @{'Idempotency-Key'=[guid]::NewGuid().ToString()}
$url = "$base/api/executions/$($a.executionId)"
Write-Output "Location $url"
Invoke-RestMethod -Uri $url -Headers @{Authorization="Bearer $env:FORGEMIND_DEMO_TOKEN"}
