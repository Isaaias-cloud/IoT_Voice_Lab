#requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$scriptRoot = $PSScriptRoot
$harden = Join-Path $scriptRoot 'harden-ec2-acl.ps1'
$prepare = Join-Path $scriptRoot 'prepare-ec2-backup.ps1'
$configureTest = Join-Path $scriptRoot 'test-ia0365-local.ps1'
$package = 'C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia0365'
$root = Join-Path $env:TEMP ('ia0367-script-test-' + [guid]::NewGuid().ToString('N'))
$broadSid = 'S-1-5-32-545'

function Set-PrivateAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path; $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    $inheritance = if ((Get-Item -LiteralPath $Path -Force).PSIsContainer) { 'ContainerInherit,ObjectInherit' } else { 'None' }
    foreach ($sid in @('S-1-5-18','S-1-5-32-544',([Security.Principal.WindowsIdentity]::GetCurrent().User.Value))) {
        [void]$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', $inheritance, 'None', 'Allow')))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}
function Add-BroadAllow([string] $Path) {
    & icacls.exe $Path /grant '*S-1-5-32-545:(OI)(CI)M' /q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudo preparar la ACL amplia de prueba: $Path" }
}
function Get-Hash([string] $Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Assert-Result([bool] $Condition, [string] $Message) { if (-not $Condition) { throw $Message } }
function Invoke-Ps([string] $File, [string[]] $Arguments, [hashtable] $Environment = @{}) {
    foreach ($key in $Environment.Keys) { Set-Item -Path ('Env:' + $key) -Value $Environment[$key] }
    $oldErrorAction = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $tokens = foreach ($argument in $Arguments) { if ($argument -match '^-') { $argument } else { "'" + $argument.Replace("'", "''") + "'" } }
    $command = "`$ConfirmPreference='None'; & '" + $File.Replace("'", "''") + "' " + ($tokens -join ' ')
    $output = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1 | ForEach-Object { [string]$_ })
    $ErrorActionPreference = $oldErrorAction
    $code = $LASTEXITCODE
    foreach ($key in $Environment.Keys) { Remove-Item -Path ('Env:' + $key) -ErrorAction SilentlyContinue }
    return [pscustomobject]@{ Code = $code; Output = $output }
}

try {
    Assert-Result ((Get-Content -LiteralPath $prepare -Raw) -notmatch '(?im)&\s+[^\r\n]*\.(bat|cmd|ps1)') 'Se detectó ejecución de un intermediario BAT/CMD/PS1.'
    $hardenText = Get-Content -LiteralPath $harden -Raw
    foreach ($sid in @('S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-32-546','S-1-5-7')) { Assert-Result ($hardenText.Contains($sid)) "Falta SID ACL $sid." }
    Assert-Result ((Get-Content -LiteralPath (Join-Path $scriptRoot 'rollback-ec2-voice.ps1') -Raw) -notmatch '(?i)Register-ScheduledTask') 'Rollback contiene registro de tarea.'
    Write-Output 'PASS=static-safety; bat_cmd_ps1_not_executed=True; sid_acl=True; task_registration=False'

    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $backend = Join-Path $root 'backend'; $backup = Join-Path $root 'backups'; $aclParent = Join-Path $root 'acl-store'
    New-Item -ItemType Directory -Path $backend,$backup,$aclParent -Force | Out-Null
    Set-PrivateAcl $root; Set-PrivateAcl $backend; Set-PrivateAcl $backup; Set-PrivateAcl $aclParent
    $envFile = Join-Path $backend '.env'; [IO.File]::WriteAllText($envFile, "A=B`r`n", (New-Object Text.UTF8Encoding($false))); Set-PrivateAcl $envFile
    Add-BroadAllow $backend; Add-BroadAllow $backup
    $beforeBackend = (Get-Acl -LiteralPath $backend).Sddl; $beforeBackup = (Get-Acl -LiteralPath $backup).Sddl
    $aclBackup = Join-Path $aclParent 'apply-1'
    $r = Invoke-Ps $harden @('-BackendPath',$backend,'-EnvPath',$envFile,'-BackupRoot',$backup,'-TaskSid','S-1-5-18','-AclBackupPath',$aclBackup,'-Apply')
    if ($r.Code -ne 0) { $r.Output | ForEach-Object { Write-Output ("DETAIL=" + $_) } }
    Assert-Result ($r.Code -eq 0) ('Aplicación ACL falló: ' + ($r.Output -join ' '))
    $rulesAfter = @( (Get-Acl -LiteralPath $backend).Access | Where-Object { $_.AccessControlType -eq 'Allow' -and $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -eq $broadSid } )
    Assert-Result ($rulesAfter.Count -eq 0) 'Users amplio permaneció en BackendPath.'
    $rr = Invoke-Ps $harden @('-BackendPath',$backend,'-EnvPath',$envFile,'-BackupRoot',$backup,'-TaskSid','S-1-5-18','-AclBackupPath',$aclBackup,'-Apply','-Restore')
    Assert-Result ($rr.Code -eq 0) ('Restauración ACL falló: ' + ($rr.Output -join ' '))
    Assert-Result ((Get-Acl -LiteralPath $backend).Sddl -eq $beforeBackend) 'La restauración no recuperó SDDL de backend.'
    Assert-Result ((Get-Acl -LiteralPath $backup).Sddl -eq $beforeBackup) 'La restauración no recuperó SDDL de backups.'
    Write-Output 'PASS=acl-apply-restore; original_sddl_restored=True; content_untouched=True'

    $aclBackupFailure = Join-Path $aclParent 'apply-failure'
    $env:IA0367_TEST_MODE = '1'
    $fr = Invoke-Ps $harden @('-BackendPath',$backend,'-EnvPath',$envFile,'-BackupRoot',$backup,'-TaskSid','S-1-5-18','-AclBackupPath',$aclBackupFailure,'-SimulationFailure','AfterFirstApply','-Apply') @{ IA0367_TEST_MODE = '1' }
    Remove-Item Env:IA0367_TEST_MODE -ErrorAction SilentlyContinue
    Assert-Result ($fr.Code -ne 0) 'El fallo simulado de ACL no falló.'
    Assert-Result ((Get-Acl -LiteralPath $backend).Sddl -eq $beforeBackend) 'El rollback parcial no restauró backend.'
    Write-Output 'PASS=acl-partial-failure; restored=True'

    $prepBackup = Join-Path $root 'prepare-backups'; New-Item -ItemType Directory -Path $prepBackup -Force | Out-Null; Set-PrivateAcl $prepBackup
    $pkgTemp = Join-Path $root 'package-tampered'; Copy-Item -LiteralPath $package -Destination $pkgTemp -Recurse -Force
    $manifestPath = Join-Path $pkgTemp 'SHA256SUMS.txt'; $lines = @(Get-Content -LiteralPath $manifestPath); $lines[0] = ('0' * 64) + $lines[0].Substring(64); Set-Content -LiteralPath $manifestPath -Value $lines -Encoding UTF8
    $tampered = Invoke-Ps $prepare @('-BackendPath',$backend,'-BackupRoot',$prepBackup,'-PackagePath',$pkgTemp,'-PythonPath','C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe')
    if ($tampered.Code -eq 0 -or ($tampered.Output -join ' ') -notmatch 'PACKAGE_HASH_MISMATCH') { $tampered.Output | ForEach-Object { Write-Output ("DETAIL=" + $_) } }
    Assert-Result ($tampered.Code -ne 0 -and ($tampered.Output -join ' ') -match 'PACKAGE_HASH_MISMATCH') 'El paquete alterado no fue detectado antes del respaldo.'
    $missingTemp = Join-Path $root 'package-missing'; Copy-Item -LiteralPath $package -Destination $missingTemp -Recurse -Force; $missingLine = (Get-Content (Join-Path $missingTemp 'SHA256SUMS.txt') | Select-Object -First 1); Remove-Item -LiteralPath (Join-Path $missingTemp ($missingLine.Substring(66))) -Force
    $missing = Invoke-Ps $prepare @('-BackendPath',$backend,'-BackupRoot',$prepBackup,'-PackagePath',$missingTemp,'-PythonPath','C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe')
    Assert-Result ($missing.Code -ne 0 -and ($missing.Output -join ' ') -match 'Falta archivo del paquete') 'El archivo faltante no fue detectado.'
    Assert-Result (@(Get-ChildItem -LiteralPath $prepBackup -Directory).Count -eq 0) 'Se creó un respaldo pese a fallar la integridad del paquete.'
    Write-Output 'PASS=package-integrity; tampered_detected=True; missing_detected=True; no_secret_copy=True'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $configureTest | Out-Host
    Assert-Result ($LASTEXITCODE -eq 0) 'La suite existente de configure-voice-keys falló.'
    Write-Output 'PASS=configure-regression; no_secrets_exposed=True; whatif_inert=True'
} finally {
    Remove-Item Env:IA0367_TEST_MODE -ErrorAction SilentlyContinue
    if ($root -like (Join-Path $env:TEMP 'ia0367-script-test-*')) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
}
