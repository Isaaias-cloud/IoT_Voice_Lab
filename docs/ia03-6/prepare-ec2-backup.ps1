#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $BackendPath = 'C:\python-apis',
    [string] $BackupRoot = 'C:\backups',
    [Parameter(Mandatory = $true)] [string] $PackagePath,
    [Parameter(Mandatory = $true)] [ValidatePattern('^[0-9A-Fa-f]{64}$')] [string] $ManifestSha256,
    [string] $TaskName = 'FastAPI_IoT',
    [string] $PythonPath = '',
    [string] $HealthBaseUrl = 'http://127.0.0.1:8000',
    [string] $LegacyEnvPath = 'C:\python-apis.env'
)

$ErrorActionPreference = 'Stop'
$script:BroadSids = @('S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-32-546','S-1-5-7')

function Get-SidValue($IdentityReference) { try { return $IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { return 'SID_UNRESOLVED' } }
function Get-BroadAllowRules([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    @($acl.Access | Where-Object { $_.AccessControlType -eq 'Allow' -and $script:BroadSids -contains (Get-SidValue $_.IdentityReference) })
}
function Assert-NoReparseChain([string] $Path, [string] $Label) {
    $full = [IO.Path]::GetFullPath($Path); $cursor = $full
    while ($cursor -and (Test-Path -LiteralPath $cursor)) {
        $item = Get-Item -LiteralPath $cursor -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "$Label contiene un punto de reanálisis: $cursor" }
        $parent = Split-Path -Parent $cursor; if ($parent -eq $cursor) { break }; $cursor = $parent
    }
}
function Write-Utf8([string] $Path, [string] $Content) { [IO.File]::WriteAllText($Path, $Content, (New-Object Text.UTF8Encoding($false))) }
function Normalize-Relative([string] $Path) { $value = $Path.Replace('\','/'); if ($value.StartsWith('./')) { $value = $value.Substring(2) }; return $value }
function Resolve-SafePythonPath([string] $Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $null }
    $trimmed = $Candidate.Trim().Trim('"')
    if ($trimmed -match '(?i)\.(bat|cmd|ps1)$' -or (Split-Path -Leaf $trimmed) -notmatch '(?i)^python(?:\d+(?:\.\d+)*)?\.exe$' -or -not (Test-Path -LiteralPath $trimmed -PathType Leaf)) { return $null }
    Assert-NoReparseChain $trimmed 'PythonPath'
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
        $text = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Candidate).Path)
        $match = [regex]::Match($text, '(?im)(?<p>[A-Za-z]:\\[^"\r\n]*python(?:\d+(?:\.\d+)*)?\.exe)')
        if ($match.Success) { $safe = Resolve-SafePythonPath $match.Groups['p'].Value; if ($safe -and (Test-PythonExecutable $safe)) { return $safe } }
    }
    return $null
}
function Read-PackageManifest([string] $Root) {
    $manifestPath = Join-Path $Root 'SHA256SUMS.txt'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw 'PACKAGE_FILE_MISSING: SHA256SUMS.txt' }
    Assert-NoReparseChain $manifestPath 'SHA256SUMS.txt'
    $entries = @()
    foreach ($line in Get-Content -LiteralPath $manifestPath) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*?(.+)$') { throw 'SHA256SUMS.txt tiene una línea inválida.' }
        $relative = Normalize-Relative $matches[2].Trim()
        if ([IO.Path]::IsPathRooted($relative) -or $relative -match '(^|/)\.\.(/|$)' -or $relative.Contains(':')) { throw "Ruta inválida en SHA256SUMS.txt: $relative" }
        $full = [IO.Path]::GetFullPath((Join-Path $Root ($relative -replace '/','\')))
        $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
        if (-not $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "PACKAGE_FILE_MISSING: $relative" }
        Assert-NoReparseChain $full "Archivo del paquete $relative"
        $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $matches[1].ToLowerInvariant()) { throw "PACKAGE_HASH_MISMATCH: $relative" }
        $entries += [pscustomobject]@{ RelativePath = $relative; SHA256 = $actual }
    }
    if ($entries.Count -eq 0 -or @($entries | Group-Object RelativePath | Where-Object Count -gt 1).Count -gt 0) { throw 'SHA256SUMS.txt no contiene un inventario único.' }
    return @($entries)
}
function Set-RestrictedDirectoryAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path; $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($identity in @([Security.Principal.WindowsIdentity]::GetCurrent().User, (New-Object Security.Principal.SecurityIdentifier('S-1-5-18')), (New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))) {
        [void]$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    if (-not (Get-Acl -LiteralPath $Path).AreAccessRulesProtected -or (Get-BroadAllowRules $Path).Count -gt 0) { throw "El directorio no quedó protegido: $Path" }
}
function Set-PrivateFileAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path; $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($sid in @('S-1-5-18','S-1-5-32-544',(Get-SidValue ([Security.Principal.WindowsIdentity]::GetCurrent().User)))) {
        [void]$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'None', 'None', 'Allow')))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    if ((Get-BroadAllowRules $Path).Count -gt 0) { throw "El archivo no quedó protegido: $Path" }
}
function Copy-PrivateFile([string] $Source, [string] $Destination) {
    Assert-NoReparseChain $Source 'Fuente de respaldo'
    New-Item -ItemType File -Path $Destination -Force | Out-Null
    Set-PrivateFileAcl $Destination
    [IO.File]::WriteAllBytes($Destination, [IO.File]::ReadAllBytes($Source))
    $hash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash
    if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ne $hash) { throw "SHA-256 no coincide para $Source" }
    return $hash
}
function Save-AclInventory([object[]] $Items, [string] $Destination, [string] $Kind) {
    $rows = @(); $seen = @{}
    foreach ($entry in @($Items)) {
        $path = [string]$entry.Path; $scope = [string]$entry.Scope
        if ($seen.ContainsKey($path)) { continue }; $seen[$path] = $true
        if (Test-Path -LiteralPath $path) {
            Assert-NoReparseChain $path "ACL $scope"
            $item = Get-Item -LiteralPath $path -Force; $acl = Get-Acl -LiteralPath $path
            $rows += [pscustomobject]@{ Path = $path; Scope = $scope; Kind = $Kind; Exists = $true; Type = $(if ($item.PSIsContainer) { 'Directory' } else { 'File' }); SDDL = $acl.Sddl; OwnerSid = (Get-SidValue $acl.Owner); InheritanceProtected = $acl.AreAccessRulesProtected; RestoreOnRollback = ($scope -in @('Backend','Env')) }
        } else {
            $rows += [pscustomobject]@{ Path = $path; Scope = $scope; Kind = $Kind; Exists = $false; Type = ''; SDDL = ''; OwnerSid = ''; InheritanceProtected = ''; RestoreOnRollback = $false }
        }
    }
    $rows | Export-Csv -LiteralPath $Destination -NoTypeInformation -Encoding UTF8
}
function Write-BackupIntegrity([string] $Root) {
    $integrity = Join-Path $Root 'backup-integrity.csv'
    $rows = foreach ($file in @(Get-ChildItem -LiteralPath $Root -File -Recurse -Force -ErrorAction Stop | Where-Object FullName -ne $integrity)) {
        Assert-NoReparseChain $file.FullName 'Archivo del respaldo'
        [pscustomobject]@{ RelativePath = Normalize-Relative $file.FullName.Substring($Root.Length + 1); SHA256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant(); Length = $file.Length }
    }
    $rows | Sort-Object RelativePath | Export-Csv -LiteralPath $integrity -NoTypeInformation -Encoding UTF8
    foreach ($row in @(Import-Csv -LiteralPath $integrity)) {
        $path = Join-Path $Root ($row.RelativePath -replace '/','\'); if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Falta archivo de respaldo: $($row.RelativePath)" }
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $row.SHA256) { throw "Integridad de respaldo inválida: $($row.RelativePath)" }
    }
}

if (-not (Test-Path -LiteralPath $BackendPath -PathType Container)) { throw "No existe BackendPath: $BackendPath" }
if (-not (Test-Path -LiteralPath (Join-Path $BackendPath '.env') -PathType Leaf)) { throw 'No existe .env.' }
if (-not (Test-Path -LiteralPath $PackagePath -PathType Container)) { throw "No existe PackagePath: $PackagePath" }
if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) { throw "No existe BackupRoot: $BackupRoot" }
Assert-NoReparseChain $BackendPath 'BackendPath'; Assert-NoReparseChain $BackupRoot 'BackupRoot'; Assert-NoReparseChain $PackagePath 'PackagePath'
$backendFull = [IO.Path]::GetFullPath($BackendPath).TrimEnd('\'); $backupFull = [IO.Path]::GetFullPath($BackupRoot).TrimEnd('\')
if ($backupFull -ieq $backendFull -or $backupFull.StartsWith($backendFull + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'BackupRoot debe estar fuera de BackendPath.' }
if ((Get-BroadAllowRules $BackupRoot).Count -gt 0) { throw 'BackupRoot tiene Allow amplio.' }
$envPath = Join-Path $BackendPath '.env'; if ((Get-BroadAllowRules $envPath).Count -gt 0) { throw '.env tiene Allow amplio.' }
if ((Test-Path -LiteralPath $LegacyEnvPath -PathType Leaf) -and (Get-BroadAllowRules $LegacyEnvPath).Count -gt 0) { throw 'El archivo legacy de entorno tiene Allow amplio.' }
$manifestPath = Join-Path $PackagePath 'SHA256SUMS.txt'; $actualManifest = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualManifest -ne $ManifestSha256.ToLowerInvariant()) { throw "PACKAGE_MANIFEST_HASH_MISMATCH: esperado=$($ManifestSha256.ToLowerInvariant())" }
$packageEntries = @(Read-PackageManifest $PackagePath)
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop; $action = @($task.Actions | Select-Object -First 1)[0]
if ([string]::IsNullOrWhiteSpace($PythonPath)) { $PythonPath = Resolve-PythonFromTask ([string]$action.Execute); if (-not $PythonPath -and (Test-Path -LiteralPath 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe' -PathType Leaf)) { $PythonPath = 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe' } }
$PythonPath = Resolve-PythonFromTask $PythonPath; if (-not $PythonPath) { throw 'NO_VERIFICABLE: python.exe no verificable.' }
$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'; $backupPath = Join-Path $BackupRoot ('FastAPI_IoT_voice_ia0368_' + $timestamp)
if (Test-Path -LiteralPath $backupPath) { throw "El respaldo ya existe: $backupPath" }
if (-not $PSCmdlet.ShouldProcess($backupPath, 'Crear respaldo protegido IA-03.6.8')) { return }

New-Item -ItemType Directory -Path $backupPath -Force | Out-Null; Set-RestrictedDirectoryAcl $backupPath
try {
    Write-Utf8 (Join-Path $backupPath 'acl-backup-root-before.sddl') ((Get-Acl -LiteralPath $BackupRoot).Sddl)
    Write-Utf8 (Join-Path $backupPath 'acl-backup-root-after.sddl') ((Get-Acl -LiteralPath $backupPath).Sddl)
    $runtimeFiles = @('.env.example','app\config.py','app\main.py','app\routers\voice.py','app\voice_ai\__init__.py','app\voice_ai\audio.py','app\voice_ai\providers.py','app\voice_ai\rate_limit.py','app\voice_ai\schemas.py','app\voice_ai\service.py','requirements.txt','tests\test_voice_ai_unit.py')
    $dependencyFiles = @('app\security.py','app\services.py','app\repositories\auth.py','app\log_redaction.py','app\database.py','app\schemas.py')
    $aclItems = @([pscustomobject]@{Path=$BackendPath;Scope='Backend'},[pscustomobject]@{Path=$envPath;Scope='Env'},[pscustomobject]@{Path=$BackupRoot;Scope='BackupRoot'})
    foreach($relative in ($runtimeFiles + $dependencyFiles)){ $aclItems += [pscustomobject]@{Path=(Join-Path $BackendPath $relative);Scope=('BackendFile:' + (Normalize-Relative $relative))} }
    Save-AclInventory $aclItems (Join-Path $backupPath 'acl-before-deployment.csv') 'BEFORE_DEPLOYMENT'
    $taskXml = Export-ScheduledTask -TaskName $TaskName -ErrorAction Stop; Write-Utf8 (Join-Path $backupPath 'FastAPI_IoT.task.xml') ($taskXml -join [Environment]::NewLine)
    Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction Stop | Export-Clixml -LiteralPath (Join-Path $backupPath 'FastAPI_IoT.task-info.xml') -Depth 4
    & $PythonPath -m pip freeze 2>$null | Set-Content -LiteralPath (Join-Path $backupPath 'pip-freeze.txt') -Encoding UTF8; if ($LASTEXITCODE -ne 0) { throw 'No se pudo inventariar pip freeze.' }
    $openapi = Invoke-WebRequest -UseBasicParsing -Uri ($HealthBaseUrl.TrimEnd('/') + '/openapi.json') -Method Get -TimeoutSec 10; Write-Utf8 (Join-Path $backupPath 'openapi.before.json') ([string]$openapi.Content)
    $packageEntries | Export-Csv -LiteralPath (Join-Path $backupPath 'deployment-manifest.csv') -NoTypeInformation -Encoding UTF8; Write-Utf8 (Join-Path $backupPath 'package-manifest.sha256') $ManifestSha256.ToLowerInvariant()
    $records = @()
    foreach($relative in $runtimeFiles){
        $source = Join-Path $BackendPath $relative; $normalized = Normalize-Relative $relative; $pkg = $packageEntries | Where-Object RelativePath -eq $normalized | Select-Object -First 1
        if (-not $pkg) { throw "Falta DeploySHA256 para $normalized" }
        $destination = Join-Path (Join-Path $backupPath 'backend') $relative
        if (Test-Path -LiteralPath $source -PathType Leaf) { Assert-NoReparseChain $source 'Archivo backend'; New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null; $hash=Copy-PrivateFile $source $destination; $records += [pscustomobject]@{RelativePath=$normalized;Status='BACKED_UP';SHA256=$hash;DeploySHA256=$pkg.SHA256} }
        else { $records += [pscustomobject]@{RelativePath=$normalized;Status='ABSENT_PREDEPLOY';SHA256='';DeploySHA256=$pkg.SHA256} }
    }
    $envBackup = Join-Path $backupPath 'secrets\.env'; New-Item -ItemType Directory -Path (Split-Path -Parent $envBackup) -Force | Out-Null; $envHash=Copy-PrivateFile $envPath $envBackup; $records += [pscustomobject]@{RelativePath='.env';Status='BACKED_UP';SHA256=$envHash;DeploySHA256=''}
    $records | Export-Csv -LiteralPath (Join-Path $backupPath 'backup-manifest.csv') -NoTypeInformation -Encoding UTF8
    if (Test-Path -LiteralPath $LegacyEnvPath -PathType Leaf) { $legacy=Join-Path $backupPath 'secrets\python-apis.env'; Copy-PrivateFile $LegacyEnvPath $legacy|Out-Null; [pscustomobject]@{Path=$LegacyEnvPath;Backup=$legacy;SHA256=(Get-FileHash $LegacyEnvPath -Algorithm SHA256).Hash;SDDL=(Get-Acl $LegacyEnvPath).Sddl}|Export-Csv -LiteralPath (Join-Path $backupPath 'sensitive-env-manifest.csv') -NoTypeInformation -Encoding UTF8 }
    $afterItems=@([pscustomobject]@{Path=$backupPath;Scope='Backup'},[pscustomobject]@{Path=(Join-Path $backupPath 'secrets');Scope='Secrets'},[pscustomobject]@{Path=$envBackup;Scope='SecretFile:.env'}); Save-AclInventory $afterItems (Join-Path $backupPath 'acl-after-backup-protection.csv') 'AFTER_BACKUP_PROTECTION'
    foreach($required in @('backup-manifest.csv','deployment-manifest.csv','acl-before-deployment.csv','acl-after-backup-protection.csv','pip-freeze.txt','openapi.before.json','secrets\.env')){if(-not(Test-Path -LiteralPath(Join-Path $backupPath $required)-PathType Leaf)){throw "Falta metadato de respaldo: $required"}}
    if ((Get-BroadAllowRules $backupPath).Count -gt 0 -or (Get-BroadAllowRules $envBackup).Count -gt 0) { throw 'El respaldo sensible no quedó protegido.' }
    Write-BackupIntegrity $backupPath
    Write-Output "Respaldo completo y validado: $backupPath"; Write-Output 'No se modificaron backend, .env, ACL originales, tarea, PATH ni dependencias.'
} catch { Write-Error $_; throw }
