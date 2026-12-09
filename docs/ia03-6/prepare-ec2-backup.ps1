#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $BackendPath = 'C:\python-apis',
    [string] $BackupRoot = 'C:\backups',
    [string] $PackagePath = '',
    [string] $TaskName = 'FastAPI_IoT',
    [string] $PythonPath = '',
    [string] $HealthBaseUrl = 'http://127.0.0.1:8000',
    [string] $LegacyEnvPath = 'C:\python-apis.env'
)

$ErrorActionPreference = 'Stop'
$script:BroadSids = @('S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-32-546','S-1-5-7')

function Get-SidValue($IdentityReference) {
    try { return $IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value }
    catch { return 'SID_UNRESOLVED' }
}
function Get-BroadAllowRules([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    $acl = Get-Acl -LiteralPath $Path
    return @($acl.Access | Where-Object { $_.AccessControlType -eq 'Allow' -and $script:BroadSids -contains (Get-SidValue $_.IdentityReference) })
}
function Assert-NotReparse([string] $Path, [string] $Label) {
    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "$Label es un punto de reanálisis; se aborta." }
    }
}
function Write-Utf8([string] $Path, [string] $Content) { [IO.File]::WriteAllText($Path, $Content, (New-Object Text.UTF8Encoding($false))) }
function Resolve-SafePythonPath([string] $Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $null }
    $trimmed = $Candidate.Trim().Trim('"')
    if ($trimmed -match '(?i)\.(bat|cmd|ps1)$' -or (Split-Path -Leaf $trimmed) -notmatch '(?i)^python(?:\d+(?:\.\d+)*)?\.exe$') { return $null }
    if (-not (Test-Path -LiteralPath $trimmed -PathType Leaf)) { return $null }
    return (Resolve-Path -LiteralPath $trimmed).Path
}
function Test-PythonExecutable([string] $Path) {
    $output = @(& $Path -c "import sys; print(sys.executable); print(sys.version_info[0])" 2>$null)
    return ($LASTEXITCODE -eq 0 -and $output.Count -ge 2 -and [string]$output[1] -eq '3')
}
function Resolve-PythonFromTask([string] $Candidate) {
    $safe = Resolve-SafePythonPath $Candidate
    if ($safe -and (Test-PythonExecutable $safe)) { return $safe }
    if ($Candidate -and $Candidate -match '(?i)\.(bat|cmd|ps1)$' -and (Test-Path -LiteralPath $Candidate -PathType Leaf)) {
        # The intermediary is inspected as text only; it is never invoked.
        $text = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Candidate).Path)
        $match = [regex]::Match($text, '(?im)(?<p>[A-Za-z]:\\[^"\r\n]*python(?:\d+(?:\.\d+)*)?\.exe)')
        if ($match.Success) {
            $safe = Resolve-SafePythonPath $match.Groups['p'].Value
            if ($safe -and (Test-PythonExecutable $safe)) { return $safe }
        }
    }
    return $null
}
function Get-FullPath([string] $Path) { return [IO.Path]::GetFullPath($Path) }
function Assert-Outside([string] $Child, [string] $Parent, [string] $Label) {
    $c = (Get-FullPath $Child).TrimEnd('\')
    $p = (Get-FullPath $Parent).TrimEnd('\')
    if ($c -ieq $p -or $c.StartsWith($p + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "$Label debe estar fuera de BackendPath." }
}
function Read-PackageManifest([string] $Root) {
    $manifestPath = Join-Path $Root 'SHA256SUMS.txt'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw 'PackagePath no contiene SHA256SUMS.txt.' }
    $entries = @()
    foreach ($line in Get-Content -LiteralPath $manifestPath) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*?(.+)$') { throw 'SHA256SUMS.txt tiene una línea inválida.' }
        $relative = $matches[2].Trim()
        if ([IO.Path]::IsPathRooted($relative) -or $relative -match '(^|[\\/])\.\.([\\/]|$)' -or $relative.Contains(':')) { throw "Ruta inválida en SHA256SUMS.txt: $relative" }
        $full = Get-FullPath (Join-Path $Root $relative)
        $rootFull = (Get-FullPath $Root).TrimEnd('\') + '\'
        if (-not $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Falta archivo del paquete: $relative" }
        $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $matches[1].ToLowerInvariant()) { throw "PACKAGE_HASH_MISMATCH: $relative" }
        Assert-NotReparse $full "Archivo del paquete $relative"
        $entries += [pscustomobject]@{ RelativePath = $relative; SHA256 = $actual }
    }
    if ($entries.Count -eq 0 -or @($entries | Group-Object RelativePath | Where-Object Count -gt 1).Count -gt 0) { throw 'SHA256SUMS.txt no contiene un inventario válido y único.' }
    return @($entries)
}
function Set-RestrictedDirectoryAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($identity in @([Security.Principal.WindowsIdentity]::GetCurrent().User, (New-Object Security.Principal.SecurityIdentifier('S-1-5-18')), (New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))) {
        $rule = New-Object Security.AccessControl.FileSystemAccessRule($identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        [void]$acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    if (-not (Get-Acl -LiteralPath $Path).AreAccessRulesProtected -or (Get-BroadAllowRules $Path).Count -gt 0) { throw "El directorio de respaldo no quedó protegido: $Path" }
}
function Set-PrivateFileAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($sid in @('S-1-5-18','S-1-5-32-544',(Get-SidValue ([Security.Principal.WindowsIdentity]::GetCurrent().User)))) {
        $rule = New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'None', 'None', 'Allow')
        [void]$acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    if ((Get-BroadAllowRules $Path).Count -gt 0) { throw "El archivo de respaldo no quedó protegido: $Path" }
}
function Copy-PrivateFile([string] $Source, [string] $Destination) {
    New-Item -ItemType File -Path $Destination -Force | Out-Null
    Set-PrivateFileAcl $Destination
    [IO.File]::WriteAllBytes($Destination, [IO.File]::ReadAllBytes($Source))
    $sourceHash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash
    if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ne $sourceHash) { throw "SHA-256 no coincide para $Source" }
    return $sourceHash
}
function Save-AclInventory([string[]] $Paths, [string] $Destination) {
    $rows = foreach ($path in $Paths | Select-Object -Unique) {
        if (Test-Path -LiteralPath $path) {
            $item = Get-Item -LiteralPath $path -Force
            $acl = Get-Acl -LiteralPath $path
            [pscustomobject]@{ Path = $path; Type = $(if ($item.PSIsContainer) { 'Directory' } else { 'File' }); SDDL = $acl.Sddl; OwnerSid = (Get-SidValue $acl.Owner); InheritanceProtected = $acl.AreAccessRulesProtected }
        }
    }
    $rows | Export-Csv -LiteralPath $Destination -NoTypeInformation -Encoding UTF8
}

if ([string]::IsNullOrWhiteSpace($PackagePath)) { throw 'PackagePath es obligatorio; no existe un paquete por defecto autorizado.' }
if (-not (Test-Path -LiteralPath $BackendPath -PathType Container)) { throw "No existe BackendPath: $BackendPath" }
if (-not (Test-Path -LiteralPath (Join-Path $BackendPath '.env') -PathType Leaf)) { throw 'No existe .env; se aborta para evitar un respaldo incompleto.' }
if (-not (Test-Path -LiteralPath $PackagePath -PathType Container)) { throw "No existe PackagePath: $PackagePath" }
if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) { throw "No existe BackupRoot: $BackupRoot; no se creará antes de validar sus ACL." }
Assert-NotReparse $BackendPath 'BackendPath'; Assert-NotReparse $BackupRoot 'BackupRoot'; Assert-NotReparse $PackagePath 'PackagePath'
Assert-Outside $BackupRoot $BackendPath 'BackupRoot'
if ((Get-BroadAllowRules $BackupRoot).Count -gt 0) { throw 'BackupRoot tiene permisos Allow para un principal amplio; corregir ACL antes de respaldar.' }
$envPath = Join-Path $BackendPath '.env'
if ((Get-BroadAllowRules $envPath).Count -gt 0) { throw 'El .env tiene permisos Allow para un principal amplio; corregir ACL antes de respaldar.' }
if ((Test-Path -LiteralPath $LegacyEnvPath -PathType Leaf) -and (Get-BroadAllowRules $LegacyEnvPath).Count -gt 0) { throw 'El archivo legacy de entorno tiene permisos Allow amplios; corregir ACL antes de respaldar.' }

# Verify every package byte before creating a backup directory or copying a secret.
$packageEntries = @(Read-PackageManifest $PackagePath)
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
$action = @($task.Actions | Select-Object -First 1)[0]
if ([string]::IsNullOrWhiteSpace($PythonPath)) {
    $PythonPath = Resolve-PythonFromTask ([string]$action.Execute)
    if (-not $PythonPath -and (Test-Path -LiteralPath 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe' -PathType Leaf)) { $PythonPath = 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe' }
}
$PythonPath = Resolve-PythonFromTask $PythonPath
if (-not $PythonPath) { throw 'NO_VERIFICABLE: no se identificó un python.exe válido sin ejecutar archivos BAT, CMD o PS1.' }

$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$backupPath = Join-Path $BackupRoot ('FastAPI_IoT_voice_ia036_' + $timestamp)
if (Test-Path -LiteralPath $backupPath) { throw "El respaldo ya existe: $backupPath" }
if (-not $PSCmdlet.ShouldProcess($backupPath, 'Crear respaldo protegido de FastAPI_IoT')) { return }

New-Item -ItemType Directory -Path $backupPath -Force | Out-Null
Set-RestrictedDirectoryAcl $backupPath
try {
    Write-Utf8 (Join-Path $backupPath 'acl-backup-root.sddl') ((Get-Acl -LiteralPath $BackupRoot).Sddl)
    Write-Utf8 (Join-Path $backupPath 'acl-backup.sddl') ((Get-Acl -LiteralPath $backupPath).Sddl)
    $runtimeFiles = @('.env.example','app\config.py','app\main.py','app\routers\voice.py','app\voice_ai\__init__.py','app\voice_ai\audio.py','app\voice_ai\providers.py','app\voice_ai\rate_limit.py','app\voice_ai\schemas.py','app\voice_ai\service.py','requirements.txt','tests\test_voice_ai_unit.py')
    $dependencyFiles = @('app\security.py','app\services.py','app\repositories\auth.py','app\log_redaction.py','app\database.py','app\schemas.py')
    $affectedPaths = @($BackendPath,$envPath,$BackupRoot) + @($runtimeFiles + $dependencyFiles | ForEach-Object { Join-Path $BackendPath $_ })
    Save-AclInventory $affectedPaths (Join-Path $backupPath 'acl-original-inventory.csv')
    $taskXml = Export-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    Write-Utf8 (Join-Path $backupPath 'FastAPI_IoT.task.xml') ($taskXml -join [Environment]::NewLine)
    Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction Stop | Export-Clixml -LiteralPath (Join-Path $backupPath 'FastAPI_IoT.task-info.xml') -Depth 4
    & $PythonPath -m pip freeze 2>$null | Set-Content -LiteralPath (Join-Path $backupPath 'pip-freeze.txt') -Encoding UTF8
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo inventariar pip freeze.' }
    $openapiResponse = Invoke-WebRequest -UseBasicParsing -Uri ($HealthBaseUrl.TrimEnd('/') + '/openapi.json') -Method Get -TimeoutSec 10
    Write-Utf8 (Join-Path $backupPath 'openapi.before.json') ([string]$openapiResponse.Content)
    $packageEntries | Export-Csv -LiteralPath (Join-Path $backupPath 'deployment-manifest.csv') -NoTypeInformation -Encoding UTF8
    $records = @()
    foreach ($relative in $runtimeFiles) {
        $source = Join-Path $BackendPath $relative
        $destination = Join-Path (Join-Path $backupPath 'backend') $relative
        if (Test-Path -LiteralPath $source -PathType Leaf) {
            New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
            $hash = Copy-PrivateFile $source $destination
            $pkg = $packageEntries | Where-Object { $_.RelativePath -eq ($relative -replace '\\','/') } | Select-Object -First 1
            $records += [pscustomobject]@{ RelativePath = $relative; Status = 'BACKED_UP'; SHA256 = $hash; DeploySHA256 = $(if ($pkg) { $pkg.SHA256 } else { '' }) }
        } else { $records += [pscustomobject]@{ RelativePath = $relative; Status = 'ABSENT_PREDEPLOY'; SHA256 = ''; DeploySHA256 = '' } }
    }
    $envBackup = Join-Path $backupPath 'secrets\.env'
    New-Item -ItemType Directory -Path (Split-Path -Parent $envBackup) -Force | Out-Null
    $envHash = Copy-PrivateFile $envPath $envBackup
    $records += [pscustomobject]@{ RelativePath = '.env'; Status = 'BACKED_UP'; SHA256 = $envHash; DeploySHA256 = '' }
    $records | Export-Csv -LiteralPath (Join-Path $backupPath 'backup-manifest.csv') -NoTypeInformation -Encoding UTF8
    if (Test-Path -LiteralPath $LegacyEnvPath -PathType Leaf) {
        $legacyBackup = Join-Path $backupPath 'secrets\python-apis.env'
        Copy-PrivateFile $LegacyEnvPath $legacyBackup | Out-Null
        [pscustomobject]@{ Path = $LegacyEnvPath; Backup = $legacyBackup; SHA256 = (Get-FileHash -LiteralPath $LegacyEnvPath -Algorithm SHA256).Hash; SDDL = (Get-Acl -LiteralPath $LegacyEnvPath).Sddl } | Export-Csv -LiteralPath (Join-Path $backupPath 'sensitive-env-manifest.csv') -NoTypeInformation -Encoding UTF8
    }
    Save-AclInventory @($backupPath,(Join-Path $backupPath 'secrets'),(Join-Path $backupPath 'secrets\.env')) (Join-Path $backupPath 'acl-backup-inventory.csv')
    if ((Get-BroadAllowRules $backupPath).Count -gt 0 -or (Get-BroadAllowRules $envBackup).Count -gt 0) { throw 'El respaldo o sus secretos terminaron con permisos amplios.' }
    Write-Output "Respaldo completo y protegido: $backupPath"
    Write-Output 'El manifiesto del paquete se verificó antes de copiar secretos; no se modificaron backend, .env, ACL originales, tarea, PATH ni dependencias.'
} catch {
    Write-Error $_
    throw
}
