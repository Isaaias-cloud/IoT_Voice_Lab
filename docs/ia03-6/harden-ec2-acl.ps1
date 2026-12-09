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
    [switch] $Apply,
    [switch] $Restore
)

$ErrorActionPreference = 'Stop'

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

function Get-BroadSids { return @('S-1-1-0', 'S-1-5-11', 'S-1-5-32-545', 'S-1-5-32-546', 'S-1-5-7') }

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

function Get-TaskSid {
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $userId = [string]$task.Principal.UserId
    if ($userId -match '^S-\d-\d+(-\d+)+$') { return $userId }
    if ($userId -match '(?i)^SYSTEM$|^NT AUTHORITY\\SYSTEM$') { return 'S-1-5-18' }
    return Resolve-AccountSid $userId
}

function Get-InventoryPaths {
    $paths = @($BackendPath, $EnvPath, $BackupRoot)
    if (Test-Path -LiteralPath $LegacyEnvPath -PathType Leaf) { $paths += $LegacyEnvPath }
    $paths += @($FastApiLogPath)
    $paths += @($CaddyLogPath)
    if (Test-Path -LiteralPath $BackupRoot -PathType Container) {
        $paths += @(Get-ChildItem -LiteralPath $BackupRoot -Force -File -Filter '.env' -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
    }
    return @($paths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
}

function Write-Result([string] $Check, [string] $Status, [string] $Detail) {
    Write-Output ("CHECK=$Check; STATUS=$Status; DETAIL=$Detail")
}

function Test-PathAcl([string] $Path, [string] $TaskSid, [string] $CaddySid) {
    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Result 'ACL' 'MISSING' ("path=$Path")
        return
    }
    $item = Get-Item -LiteralPath $Path
    $acl = Get-Acl -LiteralPath $Path
    $rules = @(Get-AclRules $Path)
    $broad = @($rules | Where-Object { $_.Sid -in (Get-BroadSids) -and $_.Type -eq 'Allow' })
    $broadDeny = @($rules | Where-Object { $_.Sid -in (Get-BroadSids) -and $_.Type -eq 'Deny' })
    $taskRules = @($rules | Where-Object { $_.Sid -eq $TaskSid -and $_.Type -eq 'Allow' })
    $caddyRules = @($rules | Where-Object { $_.Sid -eq $CaddySid -and $_.Type -eq 'Allow' })
    $status = if ($broad.Count -eq 0) { 'REQUIERE_REVISION' } else { 'REQUIERE_REVISION' }
    $detail = "path=$Path;type=$(if ($item.PSIsContainer) { 'Directory' } else { 'File' });broadAllow=$($broad.Count);broadDeny=$($broadDeny.Count);inherited=$($acl.AreAccessRulesProtected -eq $false);taskAllow=$($taskRules.Count);caddyAllow=$($caddyRules.Count);effective=NOT_COMPUTED"
    Write-Result 'ACL' $status $detail
}

function New-PrivateDirectory([string] $Path) {
    if (Test-Path -LiteralPath $Path) { throw "El destino de respaldo ACL ya existe; se requiere una ruta nueva: $Path" }
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544', (Get-SidValue ([Security.Principal.WindowsIdentity]::GetCurrent().User)))) {
        $rule = New-Object Security.AccessControl.FileSystemAccessRule(
            (New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'
        )
        [void]$acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    if (@((Get-AclRules $Path) | Where-Object { $_.Sid -in (Get-BroadSids) -and $_.Type -eq 'Allow' }).Count -gt 0) { throw "El respaldo ACL no quedó protegido: $Path" }
}

function Save-Inventory([string] $Path, [string[]] $Paths, [string] $TaskSid, [string] $CaddySid) {
    New-PrivateDirectory $Path
    $records = foreach ($target in $Paths) {
        if (Test-Path -LiteralPath $target) {
            $acl = Get-Acl -LiteralPath $target
            [pscustomobject]@{
                Path = $target
                Exists = $true
                Type = $(if ((Get-Item -LiteralPath $target).PSIsContainer) { 'Directory' } else { 'File' })
                SDDL = $acl.Sddl
                TaskSid = $TaskSid
                CaddySid = $CaddySid
            }
        } else {
            [pscustomobject]@{ Path = $target; Exists = $false; Type = ''; SDDL = ''; TaskSid = $TaskSid; CaddySid = $CaddySid }
        }
    }
    $records | Export-Csv -LiteralPath (Join-Path $Path 'acl-inventory.csv') -NoTypeInformation -Encoding UTF8
    return $records
}

function Remove-BroadAllowRules($Acl) {
    $broad = Get-BroadSids
    if (-not $Acl.AreAccessRulesProtected) { $Acl.SetAccessRuleProtection($true, $true) }
    foreach ($rule in @($Acl.Access)) {
        if ($rule.AccessControlType -eq 'Allow' -and $broad -contains (Get-SidValue $rule.IdentityReference)) {
            [void]$Acl.RemoveAccessRuleSpecific($rule)
        }
    }
}

function Add-AllowRule($Acl, [string] $Sid, [string] $Rights, [bool] $Container) {
    if ([string]::IsNullOrWhiteSpace($Sid)) { return }
    $inheritance = if ($Container) { 'ContainerInherit,ObjectInherit' } else { 'None' }
    $rule = New-Object Security.AccessControl.FileSystemAccessRule(
        (New-Object Security.Principal.SecurityIdentifier($Sid)), $Rights, $inheritance, 'None', 'Allow'
    )
    [void]$Acl.SetAccessRule($rule)
}

function Apply-PathAcl([string] $Path, [string] $TaskSid, [string] $CaddySid) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $item = Get-Item -LiteralPath $Path
    if ($item.PSIsContainer) { $security = Get-Acl -LiteralPath $Path } else { $security = Get-Acl -LiteralPath $Path }
    Remove-BroadAllowRules $security
    $isContainer = [bool]$item.PSIsContainer
    Add-AllowRule $security 'S-1-5-18' 'FullControl' $isContainer
    Add-AllowRule $security 'S-1-5-32-544' 'FullControl' $isContainer
    $isBackend = $Path.TrimEnd('\') -ieq $BackendPath.TrimEnd('\')
    $isEnv = $Path.TrimEnd('\') -ieq $EnvPath.TrimEnd('\')
    $isLog = @($FastApiLogPath + $CaddyLogPath | ForEach-Object { $_.TrimEnd('\') }) -contains $Path.TrimEnd('\')
    if ($isBackend -or $isEnv) { Add-AllowRule $security $TaskSid $(if ($isBackend) { 'ReadAndExecute' } else { 'Read' }) $isBackend }
    if ($isLog) {
        Add-AllowRule $security $(if ($Path -in $CaddyLogPath) { $CaddySid } else { $TaskSid }) 'AppendData,CreateFiles,WriteAttributes' $isContainer
    }
    Set-Acl -LiteralPath $Path -AclObject $security
}

function Restore-Inventory([string] $InventoryPath) {
    $records = Import-Csv -LiteralPath (Join-Path $InventoryPath 'acl-inventory.csv')
    foreach ($record in $records | Where-Object Exists -eq 'True') {
        if (-not (Test-Path -LiteralPath $record.Path)) { throw "Falta ruta para restaurar ACL: $($record.Path)" }
        $security = if ((Get-Item -LiteralPath $record.Path).PSIsContainer) { New-Object Security.AccessControl.DirectorySecurity } else { New-Object Security.AccessControl.FileSecurity }
        $security.SetSecurityDescriptorSddlForm($record.SDDL)
        Set-Acl -LiteralPath $record.Path -AclObject $security
        if ((Get-Acl -LiteralPath $record.Path).Sddl -ne $record.SDDL) { throw "SDDL no coincide después de restaurar: $($record.Path)" }
    }
}

$taskSid = if ([string]::IsNullOrWhiteSpace($TaskSid)) { Get-TaskSid } else { Resolve-AccountSid $TaskSid }
$caddySid = Resolve-AccountSid $CaddyAccount
$paths = Get-InventoryPaths
foreach ($path in $paths) { Test-PathAcl $path $taskSid $caddySid }

if (-not $Apply) {
    Write-Result 'ACL_PLAN' 'DIAGNOSTIC_ONLY' 'No se modificaron ACL; use -Apply de forma independiente y -Confirm después de revisar el inventario.'
    return
}

if ($Restore) {
    if ([string]::IsNullOrWhiteSpace($AclBackupPath)) { throw 'Restore requiere -AclBackupPath.' }
    if (-not $PSCmdlet.ShouldProcess($AclBackupPath, 'Restaurar SDDL exacto desde inventario ACL')) { return }
    Restore-Inventory $AclBackupPath
    Write-Result 'ACL_RESTORE' 'RESTORED' 'SDDL restaurado y verificado; no se modificaron contenidos.'
    return
}

if ([string]::IsNullOrWhiteSpace($AclBackupPath)) { throw 'Apply requiere -AclBackupPath para capturar una restauración reversible.' }
if ((Get-BroadAllowRules $BackupRoot).Count -gt 0) { throw 'BackupRoot inseguro; no se crea respaldo ACL ni se aplica ningún cambio.' }
if ($CaddyLogPath.Count -gt 0 -and [string]::IsNullOrWhiteSpace($caddySid)) { throw 'CaddyLogPath requiere -CaddyAccount para preservar su acceso explícito.' }
if (-not $PSCmdlet.ShouldProcess(($paths -join ', '), 'Aplicar ACL explícitas sin Deny y con restauración disponible')) { return }

$records = Save-Inventory $AclBackupPath $paths $taskSid $caddySid
foreach ($record in $records | Where-Object Exists -eq 'True') { Apply-PathAcl $record.Path $taskSid $caddySid }
foreach ($path in $paths) { Test-PathAcl $path $taskSid $caddySid }
Write-Result 'ACL_APPLY' 'REQUIERE_REVISION' 'Cambios aplicados solo a rutas inventariadas; acceso efectivo requiere validación independiente.'
