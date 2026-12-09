#requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot 'configure-voice-keys.ps1'
$root = Join-Path $env:TEMP ('ia0365-config-test-' + [guid]::NewGuid().ToString('N'))
$envPath = Join-Path $root '.env'
$backupRoot = Join-Path $root 'backups'

function Set-PrivateAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544', ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value))) {
        $rule = New-Object Security.AccessControl.FileSystemAccessRule(
            (New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'
        )
        [void]$acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Get-Hash([string] $Path) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

function Invoke-Case([string] $Name, [string] $SimulationFailure, [bool] $ExpectSuccess, [bool] $ExpectChanged) {
    $caseRoot = Join-Path $root $Name
    $caseEnv = Join-Path $caseRoot '.env'
    $caseBackup = Join-Path $caseRoot 'backups'
    New-Item -ItemType Directory -Path $caseBackup -Force | Out-Null
    Set-PrivateAcl $caseRoot
    Set-PrivateAcl $caseBackup
    [IO.File]::WriteAllText($caseEnv, "EXISTING=value`r`nGEMINI_MODEL=old`r`n", (New-Object Text.UTF8Encoding($false)))
    $originalHash = Get-Hash $caseEnv
    $originalSddl = (Get-Acl -LiteralPath $caseEnv).Sddl
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $scriptPath, '-EnvPath', $caseEnv, '-BackupRoot', $caseBackup, '-TestOnlyFakeKeys')
    if ($SimulationFailure -ne 'None') { $args += @('-SimulationFailure', $SimulationFailure) }
    $env:IA0365_TEST_MODE = '1'
    $oldErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $output = @(& powershell.exe @args 2>&1 | ForEach-Object { [string]$_ })
    $ErrorActionPreference = $oldErrorAction
    $exitCode = $LASTEXITCODE
    $newHash = Get-Hash $caseEnv
    $newSddl = (Get-Acl -LiteralPath $caseEnv).Sddl
    if (($ExpectSuccess -and $exitCode -ne 0) -or (-not $ExpectSuccess -and $exitCode -eq 0)) { throw "Caso $Name devolvió código inesperado: $exitCode. $($output -join ' ')" }
    if (($ExpectChanged -and $newHash -eq $originalHash) -or ((-not $ExpectChanged) -and $newHash -ne $originalHash)) { throw "Caso $Name dejó un SHA-256 inesperado." }
    if (-not $ExpectChanged -and $newSddl -ne $originalSddl) { throw "Caso $Name alteró el SDDL original." }
    $joined = $output -join [Environment]::NewLine
    if ($joined -match 'IA0365_TEST_(GEMINI|GROQ)_KEY') { throw "Caso $Name expuso una clave de prueba." }
    Write-Output "PASS=$Name; exit=$exitCode; changed=$($newHash -ne $originalHash); secrets=HIDDEN"
}

try {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    Invoke-Case 'before' 'BeforeReplace' $false $false
    Invoke-Case 'after_replace' 'AfterReplaceBeforeVerify' $false $false
    Invoke-Case 'after_verify' 'AfterVerify' $false $false
    Invoke-Case 'success' 'None' $true $true

    $whatIfRoot = Join-Path $root 'whatif'
    $whatIfEnv = Join-Path $whatIfRoot '.env'
    $whatIfBackup = Join-Path $whatIfRoot 'backups'
    New-Item -ItemType Directory -Path $whatIfBackup -Force | Out-Null
    Set-PrivateAcl $whatIfRoot
    Set-PrivateAcl $whatIfBackup
    [IO.File]::WriteAllText($whatIfEnv, "A=b`r`n", (New-Object Text.UTF8Encoding($false)))
    $whatIfHash = Get-Hash $whatIfEnv
    $env:IA0365_TEST_MODE = '1'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -EnvPath $whatIfEnv -BackupRoot $whatIfBackup -WhatIf 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0 -or (Get-Hash $whatIfEnv) -ne $whatIfHash) { throw 'WhatIf no fue inerte.' }
    Write-Output 'PASS=whatif; no_modification=True'
} finally {
    Remove-Item Env:IA0365_TEST_MODE -ErrorAction SilentlyContinue
    if ($root -like (Join-Path $env:TEMP 'ia0365-config-test-*')) {
        Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
    }
}
