param([string]$Source = 'C:\voice-api', [string]$BackupRoot = 'C:\voice-api-backups')
$ErrorActionPreference = 'Stop'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$target = Join-Path $BackupRoot "voice-api-$stamp"
New-Item -ItemType Directory -Force -Path $BackupRoot | Out-Null
Copy-Item -LiteralPath $Source -Destination $target -Recurse -Force
Write-Output "Respaldo creado en $target"
