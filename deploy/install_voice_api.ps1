param(
    [string]$InstallPath = 'C:\voice-api',
    [string]$Python = 'python'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not (Get-Command $Python -ErrorAction SilentlyContinue)) { throw "No se encontró Python: $Python" }
New-Item -ItemType Directory -Force -Path $InstallPath | Out-Null
& $Python -m venv (Join-Path $InstallPath '.venv')
$venvPython = Join-Path $InstallPath '.venv\Scripts\python.exe'
& $venvPython -m pip install --upgrade pip
& $venvPython -m pip install -r (Join-Path $InstallPath 'requirements.txt')
if (-not (Test-Path (Join-Path $InstallPath '.env'))) {
    Copy-Item (Join-Path $InstallPath '.env.example') (Join-Path $InstallPath '.env')
    Write-Warning 'Se creó .env desde .env.example. Introduce las claves directamente en EC2; no las pegues en el chat.'
}
Write-Output "Instalación preparada en $InstallPath. Falta configurar .env y registrar la tarea con autorización."
