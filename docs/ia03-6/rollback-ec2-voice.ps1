#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory = $true)] [string] $BackendPath,
    [Parameter(Mandatory = $true)] [string] $BackupPath,
    [string] $TaskName = 'FastAPI_IoT',
    [string] $HealthBaseUrl = 'http://127.0.0.1:8000',
    [string] $PythonPath = '',
    [int] $HealthAttempts = 6,
    [int] $HealthDelaySec = 5,
    [switch] $AllowStopStart,
    [switch] $StartAfterRollback,
    [switch] $RestoreAcl
)

$ErrorActionPreference = 'Stop'
$script:BroadSids = @('S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-32-546','S-1-5-7')

function Get-SidValue($IdentityReference) { try { return $IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { return 'SID_UNRESOLVED' } }
function Get-BroadAllowRules([string] $Path) { $acl = Get-Acl -LiteralPath $Path; @($acl.Access | Where-Object { $_.AccessControlType -eq 'Allow' -and $script:BroadSids -contains (Get-SidValue $_.IdentityReference) }) }
function Assert-NotReparse([string] $Path, [string] $Label) { $item = Get-Item -LiteralPath $Path -Force; if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "$Label es un punto de reanálisis." } }
function Resolve-SafePythonPath([string] $Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $null }; $trimmed = $Candidate.Trim().Trim('"')
    if ($trimmed -match '(?i)\.(bat|cmd|ps1)$' -or (Split-Path -Leaf $trimmed) -notmatch '(?i)^python(?:\d+(?:\.\d+)*)?\.exe$' -or -not (Test-Path -LiteralPath $trimmed -PathType Leaf)) { return $null }
    return (Resolve-Path -LiteralPath $trimmed).Path
}
function Set-Sddl([string] $Path, [string] $Sddl) {
    if (-not (Test-Path -LiteralPath $Path)) { throw "No existe destino para restaurar SDDL: $Path" }; $item = Get-Item -LiteralPath $Path -Force
    $security = if ($item.PSIsContainer) { New-Object Security.AccessControl.DirectorySecurity } else { New-Object Security.AccessControl.FileSecurity }; $security.SetSecurityDescriptorSddlForm($Sddl); Set-Acl -LiteralPath $Path -AclObject $security
}
function Get-SafeChildPath([string] $Root, [string] $Relative, [string] $Label) {
    if ([string]::IsNullOrWhiteSpace($Relative) -or [IO.Path]::IsPathRooted($Relative) -or $Relative.Contains(':') -or $Relative -match '(^|[\\/])\.\.([\\/]|$)') { throw "$Label contiene una ruta no relativa." }
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'; $full = [IO.Path]::GetFullPath((Join-Path $Root $Relative))
    if (-not $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) { throw "$Label sale de su raíz." }; return $full
}
function Assert-SecureBackup([string] $Root) {
    Assert-NotReparse $Root 'BackupPath'; if ((Get-BroadAllowRules $Root).Count -gt 0) { throw 'El respaldo contiene permisos Allow amplios; no se usa para rollback.' }
    $secrets = Join-Path $Root 'secrets'; if (Test-Path -LiteralPath $secrets -PathType Container) { foreach ($item in Get-ChildItem -LiteralPath $secrets -Force -Recurse) { Assert-NotReparse $item.FullName 'Archivo sensible del respaldo'; if ((Get-BroadAllowRules $item.FullName).Count -gt 0) { throw "El respaldo sensible contiene permisos Allow amplios: $($item.Name)" } } }
}
function Test-Hash([string] $Path, [string] $Expected, [string] $Label) { if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Falta $Label." }; $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash; if ($actual -ine $Expected) { throw "SHA-256 no coincide para $Label." } }
function Read-ValidatedManifest([string] $Root) {
    $path = Join-Path $Root 'backup-manifest.csv'; if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw 'Falta backup-manifest.csv.' }
    $rows = @(Import-Csv -LiteralPath $path); if ($rows.Count -eq 0) { throw 'backup-manifest.csv está vacío.' }
    $duplicates = @($rows | Group-Object RelativePath | Where-Object Count -gt 1); if ($duplicates.Count -gt 0) { throw 'backup-manifest.csv contiene rutas duplicadas.' }
    foreach ($row in $rows) {
        if ($row.Status -notin @('BACKED_UP','ABSENT_PREDEPLOY') -or $row.RelativePath -eq '' -or $row.RelativePath -eq '.env') { if ($row.RelativePath -ne '.env' -or $row.Status -ne 'BACKED_UP') { throw 'Estado o ruta inválida en backup-manifest.csv.' } }
        [void](Get-SafeChildPath $Root $row.RelativePath 'Manifest')
        if ($row.Status -eq 'BACKED_UP' -and $row.SHA256 -notmatch '^[0-9A-Fa-f]{64}$') { throw "Hash inválido en backup-manifest.csv para $($row.RelativePath)." }
        if ($row.Status -eq 'ABSENT_PREDEPLOY' -and $row.DeploySHA256 -notmatch '^[0-9A-Fa-f]{64}$') { throw "No existe hash del despliegue para demostrar la propiedad de $($row.RelativePath)." }
    }
    $envRows = @($rows | Where-Object RelativePath -eq '.env'); if ($envRows.Count -ne 1) { throw 'El manifiesto debe contener exactamente una entrada .env.' }; return $rows
}
function Restore-Bytes([string] $Source, [string] $Target, [string] $ExpectedHash) {
    Test-Hash $Source $ExpectedHash 'archivo de respaldo'
    $parent = Split-Path -Parent $Target; New-Item -ItemType Directory -Path $parent -Force | Out-Null
    $temp = Join-Path $parent ('.rollback-' + [IO.Path]::GetRandomFileName()); [IO.File]::WriteAllBytes($temp, [IO.File]::ReadAllBytes($Source))
    try {
        if (Test-Path -LiteralPath $Target -PathType Leaf) { [IO.File]::Replace($temp, $Target, $null, $true); $temp = $null } else { Move-Item -LiteralPath $temp -Destination $Target -Force; $temp = $null }
        Test-Hash $Target $ExpectedHash $Target
    } finally { if ($temp -and (Test-Path -LiteralPath $temp)) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue } }
}
function Invoke-LocalGet([string] $Name, [string] $Url) {
    try { $response = Invoke-WebRequest -UseBasicParsing -Uri $Url -Method Get -TimeoutSec 10; return [pscustomobject]@{ Check = $Name; Status = 'HTTP_' + [string]$response.StatusCode; Detail = '' } }
    catch { $status = 'ERROR'; if ($_.Exception.Response -and $_.Exception.Response.StatusCode) { $status = 'HTTP_' + [string]$_.Exception.Response.StatusCode.value__ }; return [pscustomobject]@{ Check = $Name; Status = $status; Detail = $_.Exception.GetType().Name } }
}
function Wait-Health([string] $Name, [string] $Url) {
    for ($i = 1; $i -le $HealthAttempts; $i++) { $result = Invoke-LocalGet $Name $Url; if ($result.Status -eq 'HTTP_200') { return $result }; if ($i -lt $HealthAttempts) { Start-Sleep -Seconds $HealthDelaySec } }; return $result
}
function Compare-OpenApi([string] $BeforePath) {
    if (-not (Test-Path -LiteralPath $BeforePath -PathType Leaf)) { throw 'Falta openapi.before.json.' }
    $before = Get-Content -LiteralPath $BeforePath -Raw | ConvertFrom-Json; $response = Invoke-WebRequest -UseBasicParsing -Uri ($HealthBaseUrl.TrimEnd('/') + '/openapi.json') -Method Get -TimeoutSec 10; $after = $response.Content | ConvertFrom-Json
    $bp = @($before.paths.PSObject.Properties.Name | Sort-Object); $ap = @($after.paths.PSObject.Properties.Name | Sort-Object); $same = (@($bp) -join "`n") -eq (@($ap) -join "`n")
    [pscustomobject]@{ Check = 'OpenAPI paths'; Status = $(if ($same) { 'MATCH' } else { 'DIFF' }); Detail = "Before=$($bp.Count); After=$($ap.Count)" }
}

$resolvedBackend = (Resolve-Path -LiteralPath $BackendPath).Path; $resolvedBackup = (Resolve-Path -LiteralPath $BackupPath).Path
Assert-NotReparse $resolvedBackend 'BackendPath'; Assert-SecureBackup $resolvedBackup
foreach ($required in @('backup-manifest.csv','secrets\.env','FastAPI_IoT.task.xml','openapi.before.json','pip-freeze.txt')) { if (-not (Test-Path -LiteralPath (Join-Path $resolvedBackup $required) -PathType Leaf)) { throw "El respaldo no contiene $required." } }
$manifest = @(Read-ValidatedManifest $resolvedBackup)
$resolvedPython = Resolve-SafePythonPath $PythonPath; if ($PythonPath -and -not $resolvedPython) { throw 'PythonPath no es un python.exe válido; no se ejecutó ningún intérprete.' }
if ($StartAfterRollback -and -not $AllowStopStart) { throw 'StartAfterRollback requiere -AllowStopStart.' }
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop; $wasRunning = [string]$task.State -eq 'Running'
if ($wasRunning -and -not $AllowStopStart) { throw 'La tarea está activa; se requiere -AllowStopStart para detenerla.' }
if (-not $PSCmdlet.ShouldProcess($resolvedBackend, 'Restaurar archivos verificados; no se registra nuevamente la tarea')) { return }

$stopped = $false; $completed = @()
try {
    if ($wasRunning) { Stop-ScheduledTask -TaskName $TaskName -ErrorAction Stop; $stopped = $true; Start-Sleep -Seconds 2 }
    foreach ($entry in @($manifest | Where-Object RelativePath -ne '.env')) {
        $target = Get-SafeChildPath $resolvedBackend $entry.RelativePath 'Target'
        if ($entry.Status -eq 'BACKED_UP') {
            $source = Get-SafeChildPath (Join-Path $resolvedBackup 'backend') $entry.RelativePath 'Backup source'
            Restore-Bytes $source $target $entry.SHA256; $completed += $entry.RelativePath
        } elseif (Test-Path -LiteralPath $target) {
            $current = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
            if ($current -ine $entry.DeploySHA256) { throw "No se elimina $($entry.RelativePath): el hash no demuestra que lo creó este despliegue." }
            Remove-Item -LiteralPath $target -Force; $completed += $entry.RelativePath
        }
    }
    $envEntry = @($manifest | Where-Object RelativePath -eq '.env')[0]; Restore-Bytes (Join-Path $resolvedBackup 'secrets\.env') (Join-Path $resolvedBackend '.env') $envEntry.SHA256; $completed += '.env'
    if ($RestoreAcl) {
        foreach ($pair in @(@('acl-backend.sddl',(Join-Path $resolvedBackend)), @('acl-env.sddl',(Join-Path $resolvedBackend '.env')))) { $sddlFile = Join-Path $resolvedBackup $pair[0]; if (Test-Path -LiteralPath $sddlFile -PathType Leaf) { Set-Sddl $pair[1] (Get-Content -LiteralPath $sddlFile -Raw) } }
        Write-Output 'ACL de backend y .env restauradas solo por solicitud explícita; ACL del respaldo no modificadas.'
    } else { Write-Output 'ACL reales no modificadas; use -RestoreAcl solo con autorización explícita.' }
    if ($StartAfterRollback) {
        Start-ScheduledTask -TaskName $TaskName -ErrorAction Stop; $stopped = $false
        Wait-Health '/health' ($HealthBaseUrl.TrimEnd('/') + '/health'); Wait-Health '/health/db' ($HealthBaseUrl.TrimEnd('/') + '/health/db'); Compare-OpenApi (Join-Path $resolvedBackup 'openapi.before.json')
    } else { Write-Output 'FastAPI_IoT permanece detenido; no se reinició automáticamente.' }
    Write-Output "Rollback completado para $($completed.Count) entradas verificadas. La tarea no fue registrada nuevamente y no se desinstalaron dependencias."
} catch {
    Write-Error $_
    if ($stopped) { Write-Output 'RECOVERY_REQUIRED=FastAPI_IoT quedó detenido; revisar el estado antes de cualquier inicio manual.' }
    throw
}
