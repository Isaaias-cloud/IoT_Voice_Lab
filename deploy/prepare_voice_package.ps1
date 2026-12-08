param([string]$Destination = '.\dist\voice-api')
$ErrorActionPreference = 'Stop'
if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Recurse -Force }
New-Item -ItemType Directory -Force -Path $Destination | Out-Null
Copy-Item -LiteralPath '.\voice-api\app' -Destination (Join-Path $Destination 'app') -Recurse
Copy-Item -LiteralPath '.\voice-api\requirements.txt','.\voice-api\.env.example' -Destination $Destination
Copy-Item -LiteralPath '.\deploy\install_voice_api.ps1','.\deploy\register_voice_task.ps1','.\deploy\inventory_sha256.ps1','.\deploy\backup_voice_api.ps1','.\deploy\rollback_voice_api.ps1' -Destination $Destination
Write-Output "Paquete preparado en $Destination. No contiene .env real ni .venv."
