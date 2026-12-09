#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [string] $BackendPath = 'C:\python-apis',
    [string] $EnvPath = 'C:\python-apis\.env',
    [string] $LegacyEnvPath = 'C:\python-apis.env',
    [string] $BackupRoot = 'C:\backups',
    [string] $TaskName = 'FastAPI_IoT',
    [string] $TaskSid = '',
    [string[]] $FastApiLogPath = @(),
    [string[]] $CaddyLogPath = @(),
    [string] $CaddyAccount = '',
    [string] $AclBackupPath = '',
    [ValidateSet('None', 'AfterFirstApply')]
    [string] $SimulationFailure = 'None',
    [switch] $Apply,
    [switch] $Restore
)

$ErrorActionPreference = 'Stop'
$script:BroadSids = @('S-1-1-0', 'S-1-5-11', 'S-1-5-32-545', 'S-1-5-32-546', 'S-1-5-7')

function Get-SidValue($IdentityReference) {
    try { return $IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value }
    catch {
        try { return (New-Object Security.Principal.NTAccount([string]$IdentityReference)).Translate([Security.Principal.SecurityIdentifier]).Value }
        catch { return 'SID_UNRESOLVED' }
    }
}
function Resolve-AccountSid([string] $Account) {
    if ([string]::IsNullOrWhiteSpace($Account)) { return $null }
    if ($Account -match '^S-\d-\d+(-\d+)+$') { return $Account }
    return (New-Object Security.Principal.NTAccount($Account)).Translate([Security.Principal.SecurityIdentifier]).Value
}
function Get-BroadAllowRules([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    $acl = Get-Acl -LiteralPath $Path
    return @($acl.Access | Where-Object {
        $_.AccessControlType -eq 'Allow' -and $script:BroadSids -contains (Get-SidValue $_.IdentityReference)
    })
}
function Get-AclRules([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    return @($acl.Access | ForEach-Object {
        [pscustomobject]@{
            Sid = Get-SidValue $_.IdentityReference
            Type = [string]$_.AccessControlType
            Rights = [string]$_.FileSystemRights
            Inherited = [string]$_.IsInherited
            Inheritance = [string]$_.InheritanceFlags
            Propagation = [string]$_.PropagationFlags
        }
    })
}
function Assert-NotReparse([string] $Path, [string] $Label) {
    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "$Label es un punto de reanálisis; se aborta." }
    }
}
function Assert-SafeBackupDirectory([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "No existe el respaldo ACL: $Path" }
    Assert-NotReparse $Path 'AclBackupPath'
    $acl = Get-Acl -LiteralPath $Path
    $ownerSid = Get-SidValue $acl.Owner
    if ($ownerSid -notin @('S-1-5-18', 'S-1-5-32-544', (Get-SidValue ([Security.Principal.WindowsIdentity]::GetCurrent().User)))) {
        throw 'El propietario del respaldo ACL no es SYSTEM, Administrators ni la cuenta actual.'
    }
    if (-not $acl.AreAccessRulesProtected -or (Get-BroadAllowRules $Path).Count -gt 0) { throw 'AclBackupPath no está protegido de forma independiente.' }
}
function Get-TaskSid {
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $userId = [string]$task.Principal.UserId
    if ($userId -match '^S-\d-\d+(-\d+)+$') { return $userId }
    if ($userId -match '(?i)^SYSTEM$|^NT AUTHORITY\\SYSTEM$') { return 'S-1-5-18' }
    return Resolve-AccountSid $userId
}
function Get-SensitiveDescendants([string] $Root) {
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { return @() }
    $patterns = @('*.env', '.env*', '*secret*', '*token*', '*credential*', '*password*', 'replace-original.env')
    $all = @(Get-ChildItem -LiteralPath $Root -Force -Recurse -ErrorAction SilentlyContinue)
    return @($all | Where-Object {
        $name = $_.Name
        @($patterns | Where-Object { $name -like $_ }).Count -gt 0
    } | Select-Object -ExpandProperty FullName)
}
function Get-InventoryPaths {
    $paths = @($BackendPath, $EnvPath, $BackupRoot, $LegacyEnvPath) + @($FastApiLogPath) + @($CaddyLogPath)
    $paths += @(Get-SensitiveDescendants $BackupRoot)
    return @($paths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
}
function Write-Result([string] $Check, [string] $Status, [string] $Detail) {
    Write-Output "CHECK=$Check; STATUS=$Status; DETAIL=$Detail"
}
function Test-PathAcl([string] $Path, [string] $TaskSidValue, [string] $CaddySid) {
    if (-not (Test-Path -LiteralPath $Path)) { Write-Result 'ACL' 'MISSING' "path=$Path"; return }
    $item = Get-Item -LiteralPath $Path -Force
    $acl = Get-Acl -LiteralPath $Path
    $rules = @(Get-AclRules $Path)
    $broadAllow = @($rules | Where-Object { $_.Sid -in $script:BroadSids -and $_.Type -eq 'Allow' })
    $broadDeny = @($rules | Where-Object { $_.Sid -in $script:BroadSids -and $_.Type -eq 'Deny' })
    $taskAllow = @($rules | Where-Object { $_.Sid -eq $TaskSidValue -and $_.Type -eq 'Allow' })
    $caddyAllow = @($rules | Where-Object { $_.Sid -eq $CaddySid -and $_.Type -eq 'Allow' })
    $detail = "path=$Path;type=$(if ($item.PSIsContainer) { 'Directory' } else { 'File' });broadAllow=$($broadAllow.Count);broadDeny=$($broadDeny.Count);inheritanceEnabled=$(-not $acl.AreAccessRulesProtected);taskAllow=$($taskAllow.Count);caddyAllow=$($caddyAllow.Count);effective=NOT_COMPUTED"
    Write-Result 'ACL' 'REQUIERE_REVISION' $detail
}
function New-PrivateDirectory([string] $Path) {
    if (Test-Path -LiteralPath $Path) { throw "La ruta de respaldo ACL ya existe; se requiere una ruta nueva: $Path" }
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { throw "Debe existir el padre del respaldo ACL: $parent" }
    Assert-NotReparse $parent 'Padre de AclBackupPath'
    if ((Get-BroadAllowRules $parent).Count -gt 0) { throw 'El padre de AclBackupPath tiene Allow amplio; no se puede crear un respaldo independiente.' }
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544', (Get-SidValue ([Security.Principal.WindowsIdentity]::GetCurrent().User)))) {
        $rule = New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        [void]$acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    Assert-SafeBackupDirectory $Path
}
function Save-Inventory([string] $Path, [string[]] $Paths, [string] $TaskSidValue, [string] $CaddySid) {
    New-PrivateDirectory $Path
    $records = foreach ($target in $Paths) {
        if (Test-Path -LiteralPath $target) {
            $item = Get-Item -LiteralPath $target -Force
            $acl = Get-Acl -LiteralPath $target
            [pscustomobject]@{ Path = $target; Exists = $true; Type = $(if ($item.PSIsContainer) { 'Directory' } else { 'File' }); SDDL = $acl.Sddl; OwnerSid = (Get-SidValue $acl.Owner); InheritanceProtected = $acl.AreAccessRulesProtected; TaskSid = $TaskSidValue; CaddySid = $CaddySid }
        } else {
            [pscustomobject]@{ Path = $target; Exists = $false; Type = ''; SDDL = ''; OwnerSid = ''; InheritanceProtected = ''; TaskSid = $TaskSidValue; CaddySid = $CaddySid }
        }
    }
    $records | Export-Csv -LiteralPath (Join-Path $Path 'acl-inventory.csv') -NoTypeInformation -Encoding UTF8
    return @($records)
}
function Remove-BroadAllowRules($Acl) {
    # Do not preserve inherited broad entries. Retain only the explicit principals
    # re-added by Apply-PathAcl; this also avoids requiring SeSecurityPrivilege.
    if (-not $Acl.AreAccessRulesProtected) { $Acl.SetAccessRuleProtection($true, $false) }
    foreach ($rule in @($Acl.Access)) {
        if ($rule.AccessControlType -eq 'Allow' -and $script:BroadSids -contains (Get-SidValue $rule.IdentityReference)) { [void]$Acl.RemoveAccessRuleSpecific($rule) }
    }
}
function Add-AllowRule($Acl, [string] $Sid, [string] $Rights, [bool] $Container) {
    if ([string]::IsNullOrWhiteSpace($Sid)) { return }
    $inheritance = if ($Container) { 'ContainerInherit,ObjectInherit' } else { 'None' }
    $rule = New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($Sid)), $Rights, $inheritance, 'None', 'Allow')
    [void]$Acl.SetAccessRule($rule)
}
function Apply-PathAcl([string] $Path, [string] $TaskSidValue, [string] $CaddySid) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $item = Get-Item -LiteralPath $Path -Force
    # icacls changes only the DACL and works for an Administrator without
    # requiring SeSecurityPrivilege to carry a SACL from Get-Acl.
    & icacls.exe $Path /inheritance:d /q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudo desactivar la herencia DACL: $Path" }
    foreach ($sid in $script:BroadSids) {
        & icacls.exe $Path /remove:g ("*$sid") /q | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "No se pudo retirar Allow amplio $sid de $Path" }
    }
    $isContainer = [bool]$item.PSIsContainer
    $grants = @('*S-1-5-18:F', '*S-1-5-32-544:F')
    $isBackend = $Path.TrimEnd('\') -ieq $BackendPath.TrimEnd('\')
    $isEnv = $Path.TrimEnd('\') -ieq $EnvPath.TrimEnd('\')
    $isFastLog = @($FastApiLogPath | ForEach-Object { $_.TrimEnd('\') }) -contains $Path.TrimEnd('\')
    $isCaddyLog = @($CaddyLogPath | ForEach-Object { $_.TrimEnd('\') }) -contains $Path.TrimEnd('\')
    if ($isBackend -or $isEnv) { $grants += ('*' + $TaskSidValue + ':' + $(if ($isBackend) { 'RX' } else { 'R' })) }
    if ($isFastLog) { $grants += ('*' + $TaskSidValue + ':AD,WD,WA') }
    if ($isCaddyLog) { $grants += ('*' + $CaddySid + ':AD,WD,WA') }
    & icacls.exe $Path /grant:r $grants /q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudieron aplicar los permisos explícitos: $Path" }
}
function Restore-DaclFromSddl([string] $Path, [string] $Sddl) {
    if (-not ('IA0367.NativeAcl' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace IA0367 {
    public static class NativeAcl {
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        public static extern uint SetNamedSecurityInfo(string name, int objectType, uint securityInfo, IntPtr owner, IntPtr group, IntPtr dacl, IntPtr sacl);
    }
}
'@
    }
    $raw = New-Object Security.AccessControl.RawSecurityDescriptor($Sddl)
    if ($null -eq $raw.DiscretionaryAcl) { throw "El inventario no contiene DACL para $Path" }
    $bytes = New-Object byte[] $raw.DiscretionaryAcl.BinaryLength
    $raw.DiscretionaryAcl.GetBinaryForm($bytes, 0)
    $ptr = [Runtime.InteropServices.Marshal]::AllocHGlobal($bytes.Length)
    try {
        [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $ptr, $bytes.Length)
        $flags = [uint32]4
        if (($raw.ControlFlags -band [Security.AccessControl.ControlFlags]::DiscretionaryAclProtected) -ne 0) { $flags = [uint32]($flags -bor [int64]2147483648) } else { $flags = [uint32]($flags -bor [int64]536870912) }
        $code = [IA0367.NativeAcl]::SetNamedSecurityInfo($Path, 1, $flags, [IntPtr]::Zero, [IntPtr]::Zero, $ptr, [IntPtr]::Zero)
        if ($code -ne 0) { throw (New-Object ComponentModel.Win32Exception([int]$code)).Message }
    } finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($ptr) }
}
function Restore-Inventory([string] $InventoryPath) {
    Assert-SafeBackupDirectory $InventoryPath
    $records = @(Import-Csv -LiteralPath (Join-Path $InventoryPath 'acl-inventory.csv'))
    foreach ($record in @($records | Where-Object { $_.Exists -eq 'True' })) {
        if (-not (Test-Path -LiteralPath $record.Path)) { throw "Falta ruta para restaurar ACL: $($record.Path)" }
        Restore-DaclFromSddl $record.Path $record.SDDL
        if ((Get-Acl -LiteralPath $record.Path).Sddl -ne $record.SDDL) { throw "SDDL no coincide después de restaurar: $($record.Path)" }
    }
}

$taskSid = if ([string]::IsNullOrWhiteSpace($TaskSid)) { Get-TaskSid } else { Resolve-AccountSid $TaskSid }
$caddySid = Resolve-AccountSid $CaddyAccount
$paths = Get-InventoryPaths
foreach ($path in $paths) { Test-PathAcl $path $taskSid $caddySid }
if (-not $Apply) {
    Write-Result 'ACL_PLAN' 'DIAGNOSTIC_ONLY' 'No se modificaron ACL; el acceso efectivo queda NOT_COMPUTED y requiere validación independiente.'
    return
}
if ($Restore) {
    if ([string]::IsNullOrWhiteSpace($AclBackupPath)) { throw 'Restore requiere -AclBackupPath.' }
    if (-not $PSCmdlet.ShouldProcess($AclBackupPath, 'Restaurar SDDL exacto desde inventario ACL')) { return }
    Restore-Inventory $AclBackupPath
    Write-Result 'ACL_RESTORE' 'RESTORED' 'SDDL restaurado y verificado; no se modificaron contenidos.'
    return
}
if ([string]::IsNullOrWhiteSpace($AclBackupPath)) { throw 'Apply requiere -AclBackupPath independiente y nuevo.' }
if ($CaddyLogPath.Count -gt 0 -and [string]::IsNullOrWhiteSpace($caddySid)) { throw 'CaddyLogPath requiere -CaddyAccount para preservar su acceso explícito.' }
if (-not $PSCmdlet.ShouldProcess(($paths -join ', '), 'Aplicar ACL explícitas sin Deny y con restauración disponible')) { return }

$records = $null
$appliedCount = 0
try {
    $records = Save-Inventory $AclBackupPath $paths $taskSid $caddySid
    foreach ($record in @($records | Where-Object { $_.Exists -eq 'True' })) {
        Apply-PathAcl $record.Path $taskSid $caddySid
        $appliedCount++
        if ($SimulationFailure -eq 'AfterFirstApply' -and $env:IA0367_TEST_MODE -eq '1' -and $appliedCount -eq 1) { throw 'Fallo simulado en punto controlado: AfterFirstApply' }
    }
    foreach ($path in $paths) { Test-PathAcl $path $taskSid $caddySid }
    Write-Result 'ACL_APPLY' 'REQUIERE_REVISION' 'Cambios aplicados solo a rutas inventariadas; acceso efectivo requiere validación independiente.'
} catch {
    $failure = $_
    if ($records -and $appliedCount -gt 0) {
        try { Restore-Inventory $AclBackupPath; Write-Result 'ACL_PARTIAL_ROLLBACK' 'RESTORED' 'El fallo parcial fue revertido con SDDL del inventario protegido.' }
        catch { throw "Fallo crítico: no se pudo revertir ACL después de un fallo parcial. Original=$($failure.Exception.Message); Restauración=$($_.Exception.Message)" }
    }
    throw
}
