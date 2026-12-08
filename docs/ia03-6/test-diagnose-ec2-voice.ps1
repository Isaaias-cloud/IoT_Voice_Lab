#requires -Version 5.1
[CmdletBinding()]
param(
    [string] $DiagnosticPath = '',
    [string] $BackendPath = 'C:\python-apis',
    [string] $PackagePath = 'C:\deploy_voice_ia035',
    [string] $BaselinePath = ''
)

$ErrorActionPreference = 'Stop'
$passed = 0
if ([string]::IsNullOrWhiteSpace($DiagnosticPath)) { $DiagnosticPath = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) 'diagnose-ec2-voice.ps1' }

function Assert-True([bool] $Condition, [string] $Name) {
    if (-not $Condition) { throw "FAIL: $Name" }
    $script:passed++
    Write-Output "PASS: $Name"
}

function Invoke-Diagnostic([string] $Package, [string] $Target, [string] $Baseline, [string] $Python) {
    $args = @(
        '-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',$DiagnosticPath,
        '-BackendPath',$Target,'-PackagePath',$Package,
        '-PythonPath',$Python,'-TaskName','IA0361_Test_Task','-HealthBaseUrl','http://127.0.0.1:9'
    )
    if (-not [string]::IsNullOrWhiteSpace($Baseline)) { $args += @('-BaselinePath',$Baseline) }
    return ((powershell.exe @args 2>&1) | Out-String)
}

if (-not (Test-Path -LiteralPath $DiagnosticPath -PathType Leaf)) { throw "No existe diagnóstico: $DiagnosticPath" }
$source = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $DiagnosticPath).Path)
$python = (Get-Command python.exe -ErrorAction Stop).Source
$beforeBackend = (Get-FileHash -LiteralPath (Join-Path $BackendPath 'app\config.py') -Algorithm SHA256).Hash
$beforeManifest = (Get-FileHash -LiteralPath (Join-Path $PackagePath 'SHA256SUMS.txt') -Algorithm SHA256).Hash

Assert-True ($source -notmatch '(?m)&\s*\$taskExecute|Start-Process|Invoke-Expression') 'Nunca ejecuta el intermediario de la tarea'
Assert-True ($source -match '\(bat\|cmd\|ps1\)' -and $source -match 'Resolve-SafePythonPath') 'Rechaza BAT/CMD/PS1 como Python'
Assert-True ($source -match 'Read-Intermediary' -and $source -match 'ReadAllText') 'Lee el wrapper solamente en memoria'
Assert-True ($source -match 'S-1-1-0' -and $source -match 'S-1-5-11' -and $source -match 'S-1-5-32-545' -and $source -match 'S-1-5-32-546' -and $source -match 'S-1-5-7') 'Usa SIDs de principales amplios'
Assert-True ($source -match 'Translate\(\[Security\.Principal\.SecurityIdentifier\]\)' -and $source -match 'AllowChangeAcl' -and $source -match 'DenyBroad') 'Audita SID, Allow, Deny y cambio de ACL'
Assert-True ($source -match 'PACKAGE_MATCH' -and $source -match 'PACKAGE_HASH_MISMATCH' -and $source -match 'PACKAGE_FILE_MISSING') 'Distingue estados de integridad del paquete'
Assert-True ($source -match 'TARGET_MATCH_NEW' -and $source -match 'TARGET_MATCH_BASELINE' -and $source -match 'TARGET_NEW_FILE|TARGET_FILE_MISSING' -and $source -match 'TARGET_UNEXPECTED_DIFF') 'Distingue target nuevo, baseline, faltante y diff inesperado'
Assert-True ($source -match 'Value=NOT_SHOWN' -and $source -match 'Arguments=NOT_SHOWN' -and $source -match 'EffectiveAccess=NOT_COMPUTED') 'No expone secretos ni afirma acceso efectivo no calculado'
Assert-True ($source -match 'Set-Acl|Copy-Item|Remove-Item|Start-ScheduledTask|Stop-ScheduledTask' -eq $false) 'Diagnóstico no modifica ACL, archivos ni servicios'
$backupScript = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $DiagnosticPath) 'prepare-ec2-backup.ps1'))
$keysScript = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $DiagnosticPath) 'configure-voice-keys.ps1'))
$rollbackScript = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $DiagnosticPath) 'rollback-ec2-voice.ps1'))
Assert-True ($backupScript -match 'S-1-1-0' -and $backupScript -match 'S-1-5-11' -and $backupScript -match 'Resolve-SafePythonPath' -and $backupScript -notmatch 'Resolve-ExecutablePath') 'Respaldo usa SID y no resuelve wrappers como Python'
Assert-True ($keysScript -match 'S-1-1-0' -and $keysScript -match 'S-1-5-11' -and $keysScript -match 'Read-Host -Prompt .*AsSecureString') 'Claves usa SID y entrada oculta'
Assert-True ($rollbackScript -match 'acl-backend\.sddl' -and $rollbackScript -match 'acl-env\.sddl' -and $rollbackScript -notmatch 'pip uninstall') 'Rollback restaura ACL y no elimina dependencias compartidas'

$currentOutput = Invoke-Diagnostic $PackagePath $BackendPath $BaselinePath $python
Assert-True ($currentOutput -match 'CHECK=PythonPath; STATUS=PYTHON_VALIDO') 'Identifica un intérprete Python válido'
Assert-True ($currentOutput -match 'TARGET_MATCH_NEW') 'Distingue archivos del target que corresponden a la versión nueva'
Assert-True ($currentOutput -match 'TARGET_NEW_FILE') 'Distingue archivos nuevos frente al baseline'
Assert-True ($currentOutput -notmatch 'FAKE_SECRET_IA0361') 'No expone secretos de prueba'

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('ia0361_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
try {
    $alteredPackage = Join-Path $tempRoot 'package'
    Copy-Item -LiteralPath $PackagePath -Destination $alteredPackage -Recurse -Force
    Add-Content -LiteralPath (Join-Path $alteredPackage 'README.md') -Value "`nfixture-altered"
    Remove-Item -LiteralPath (Join-Path $alteredPackage 'install-local.ps1') -Force
    $alteredOutput = Invoke-Diagnostic $alteredPackage $BackendPath $BaselinePath $python
    Assert-True ($alteredOutput -match 'PACKAGE_HASH_MISMATCH') 'Detecta paquete alterado'
    Assert-True ($alteredOutput -match 'PACKAGE_FILE_MISSING') 'Detecta archivo faltante del paquete'

    $fixtureBackend = Join-Path $tempRoot 'backend'
    New-Item -ItemType Directory -Path $fixtureBackend -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $fixtureBackend '.env'), "GEMINI_API_KEY=FAKE_SECRET_IA0361`r`nVOICE_FFPROBE_PATH=C:\__missing__\ffprobe.exe`r`n")
    $fixtureOutput = Invoke-Diagnostic $PackagePath $fixtureBackend '' $python
    Assert-True ($fixtureOutput -match 'CHECK=ffprobe configuración; STATUS=NO_RESUELTA') 'Informa ffprobe no resuelto por configuración'
    Assert-True ($fixtureOutput -match 'TARGET_FILE_MISSING') 'Detecta archivos target faltantes'
    Assert-True ($fixtureOutput -notmatch 'FAKE_SECRET_IA0361') 'No imprime valores del .env'
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}

$afterBackend = (Get-FileHash -LiteralPath (Join-Path $BackendPath 'app\config.py') -Algorithm SHA256).Hash
$afterManifest = (Get-FileHash -LiteralPath (Join-Path $PackagePath 'SHA256SUMS.txt') -Algorithm SHA256).Hash
Assert-True ($beforeBackend -eq $afterBackend -and $beforeManifest -eq $afterManifest) 'No modifica backend ni paquete'

Write-Output "Diagnóstico corregido: $passed pruebas aisladas aprobadas. No se ejecutó start_api.bat, no se accedió a AWS y no se modificó producción."
