param(
    [string]$InstallPath = 'C:\voice-api',
    [string]$TaskName = 'FastAPI_Voice_Lab',
    [int]$Port = 8001
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$python = Join-Path $InstallPath '.venv\Scripts\python.exe'
if (-not (Test-Path $python)) { throw "No existe el entorno virtual: $python" }
$action = New-ScheduledTaskAction -Execute $python -Argument "-m uvicorn app.main:app --host 127.0.0.1 --port $Port" -WorkingDirectory $InstallPath
$trigger = New-ScheduledTaskTrigger -AtStartup
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Description 'IoT Voice Lab auxiliary FastAPI service' -Force
Write-Output "Tarea $TaskName registrada. Verifica logs y salud antes de modificar Caddy."
