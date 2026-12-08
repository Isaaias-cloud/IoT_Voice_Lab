param([Parameter(Mandatory=$true)][string]$BackupPath, [string]$Target = 'C:\voice-api')
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $BackupPath)) { throw "No existe el respaldo indicado." }
if (-not (Test-Path -LiteralPath $Target)) { throw "No existe el destino indicado." }
Stop-ScheduledTask -TaskName 'FastAPI_Voice_Lab' -ErrorAction SilentlyContinue
Get-ChildItem -LiteralPath $Target -Force | Remove-Item -Recurse -Force
Copy-Item -LiteralPath (Join-Path $BackupPath '*') -Destination $Target -Recurse -Force
Write-Output "Rollback aplicado desde $BackupPath. Valida el servicio antes de iniciarlo."
