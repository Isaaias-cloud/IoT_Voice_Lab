#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $BackendPath = 'C:\python-apis',
    [string] $BackupRoot = 'C:\backups',
    [string] $PackagePath = 'C:\deploy_voice_ia035',
    [string] $TaskName = 'FastAPI_IoT',
    [string] $PythonPath = '',
    [string] $HealthBaseUrl = 'http://127.0.0.1:8000',
    [string] $LegacyEnvPath = 'C:\python-apis.env'
)

$ErrorActionPreference = 'Stop'

function Resolve-SafePythonPath([string] $Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $null }
    $trimmed = $Candidate.Trim().Trim('"')
    if ($trimmed -match '(?i)\.(bat|cmd|ps1)$') { return $null }
    if ((Split-Path -Leaf $trimmed) -notmatch '(?i)^python(?:\d+(?:\.\d+)*)?\.exe$') { return $null }
    if (Test-Path -LiteralPath $trimmed -PathType Leaf) { return (Resolve-Path -LiteralPath $trimmed).Path }
    return $null
}

function Write-Utf8([string] $Path, [string] $Content) {
    [IO.File]::WriteAllText($Path, $Content, (New-Object Text.UTF8Encoding($false)))
}

function Get-BroadAllowRules([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    $broadSids = @('S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-32-546','S-1-5-7')
    @($acl.Access | Where-Object {
        $sid = 'SID_UNRESOLVED'; try { $sid = $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { $sid = [string]$_.IdentityReference }
        $_.AccessControlType -eq 'Allow' -and $broadSids -contains $sid
    })
}

function Save-Sddl([string] $Path, [string] $Destination) {
    if (Test-Path -LiteralPath $Path) {
        Write-Utf8 $Destination ((Get-Acl -LiteralPath $Path).Sddl)
    }
}

function Set-RestrictedDirectoryAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    $identities = @(
        [Security.Principal.WindowsIdentity]::GetCurrent().User,
        (New-Object Security.Principal.SecurityIdentifier('S-1-5-18')),
        (New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544'))
    ) | Select-Object -Unique
    foreach ($identity in $identities) {
        $rule = New-Object Security.AccessControl.FileSystemAccessRule(
            $identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'
        )
        [void]$acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    $after = Get-Acl -LiteralPath $Path
    if (-not $after.AreAccessRulesProtected -or (Get-BroadAllowRules $Path).Count -gt 0) {
        throw "El directorio de respaldo no quedó protegido: $Path"
    }
}

if (-not (Test-Path -LiteralPath $BackendPath -PathType Container)) { throw "No existe BackendPath: $BackendPath" }
if (-not (Test-Path -LiteralPath (Join-Path $BackendPath '.env') -PathType Leaf)) { throw 'No existe .env; se aborta para evitar un respaldo incompleto.' }
if (-not (Test-Path -LiteralPath $PackagePath -PathType Container)) { throw "No existe PackagePath: $PackagePath" }
if ($BackupRoot.TrimEnd('\') -eq $BackendPath.TrimEnd('\') -or $BackupRoot.StartsWith($BackendPath.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'BackupRoot debe estar fuera de BackendPath.'
}
if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) { throw "No existe BackupRoot: $BackupRoot; no se creará antes de validar sus ACL." }
if ((Get-BroadAllowRules $BackupRoot).Count -gt 0) { throw 'BackupRoot tiene permisos Allow para un principal amplio; corregir ACL antes de respaldar.' }

$envPath = Join-Path $BackendPath '.env'
if ((Get-BroadAllowRules $envPath).Count -gt 0) {
    throw 'El .env tiene permisos Allow para un principal amplio; corregir ACL antes de respaldar.'
}
if (Test-Path -LiteralPath $LegacyEnvPath -PathType Leaf) {
    if ((Get-BroadAllowRules $LegacyEnvPath).Count -gt 0) {
        throw 'C:\python-apis.env tiene permisos Allow para un principal amplio; corregir ACL antes de respaldar.'
    }
}

$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
$action = @($task.Actions | Select-Object -First 1)[0]
if ([string]::IsNullOrWhiteSpace($PythonPath)) {
    $candidate = Resolve-SafePythonPath ([string]$action.Execute)
    if ($candidate -and (Split-Path -Leaf $candidate) -match '^python(\.exe)?$') { $PythonPath = $candidate }
}
$PythonPath = Resolve-SafePythonPath $PythonPath
if (-not $PythonPath) { throw 'No se pudo resolver Python del task; proporcionar -PythonPath explícito.' }

$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$backupPath = Join-Path $BackupRoot ('FastAPI_IoT_voice_ia036_' + $timestamp)
if (Test-Path -LiteralPath $backupPath) { throw "El respaldo ya existe: $backupPath" }

if (-not $PSCmdlet.ShouldProcess($backupPath, 'Crear respaldo protegido de FastAPI_IoT')) { return }

New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
New-Item -ItemType Directory -Path $backupPath -Force | Out-Null
Save-Sddl $BackupRoot (Join-Path $backupPath 'acl-backup-root.sddl')
Set-RestrictedDirectoryAcl $backupPath

try {
    Save-Sddl $BackendPath (Join-Path $backupPath 'acl-backend.sddl')
    Save-Sddl $envPath (Join-Path $backupPath 'acl-env.sddl')
    Save-Sddl $backupPath (Join-Path $backupPath 'acl-backup.sddl')

    $taskXml = Export-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    Write-Utf8 (Join-Path $backupPath 'FastAPI_IoT.task.xml') ($taskXml -join [Environment]::NewLine)
    $taskInfo = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction Stop
    $taskInfo | Export-Clixml -LiteralPath (Join-Path $backupPath 'FastAPI_IoT.task-info.xml') -Depth 4

    $freezePath = Join-Path $backupPath 'pip-freeze.txt'
    & $PythonPath -m pip freeze 2>$null | Set-Content -LiteralPath $freezePath -Encoding UTF8
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $freezePath)) { throw 'No se pudo inventariar pip freeze.' }

    $openapiResponse = Invoke-WebRequest -UseBasicParsing -Uri ($HealthBaseUrl.TrimEnd('/') + '/openapi.json') -Method Get -TimeoutSec 10
    Write-Utf8 (Join-Path $backupPath 'openapi.before.json') ([string]$openapiResponse.Content)

    $runtimeFiles = @(
        '.env.example', 'app\config.py', 'app\main.py', 'app\routers\voice.py',
        'app\voice_ai\__init__.py', 'app\voice_ai\audio.py', 'app\voice_ai\providers.py',
        'app\voice_ai\rate_limit.py', 'app\voice_ai\schemas.py', 'app\voice_ai\service.py',
        'requirements.txt', 'tests\test_voice_ai_unit.py'
    )
    $dependencyFiles = @(
        'app\security.py', 'app\services.py', 'app\repositories\auth.py',
        'app\log_redaction.py', 'app\database.py', 'app\schemas.py'
    )
    $affectedPaths = @($BackendPath, $envPath, $BackupRoot) + @($runtimeFiles | ForEach-Object { Join-Path $BackendPath $_ }) + @($dependencyFiles | ForEach-Object { Join-Path $BackendPath $_ })
    $aclInventory = foreach ($affected in ($affectedPaths | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $affected) {
            $item = Get-Item -LiteralPath $affected
            [pscustomobject]@{
                Path = $affected
                Type = $(if ($item.PSIsContainer) { 'Directory' } else { 'File' })
                SDDL = (Get-Acl -LiteralPath $affected).Sddl
            }
        }
    }
    $aclInventory | Export-Csv -LiteralPath (Join-Path $backupPath 'acl-inventory.csv') -NoTypeInformation -Encoding UTF8
    if (-not (Test-Path -LiteralPath (Join-Path $backupPath 'acl-inventory.csv'))) { throw 'Falta inventario ACL.' }
    $dependencyInventory = foreach ($relative in $dependencyFiles) {
        $source = Join-Path $BackendPath $relative
        if (Test-Path -LiteralPath $source -PathType Leaf) {
            [pscustomobject]@{ RelativePath = $relative; Status = 'PRESENT'; SHA256 = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash; SDDL = (Get-Acl -LiteralPath $source).Sddl }
        } else {
            [pscustomobject]@{ RelativePath = $relative; Status = 'MISSING'; SHA256 = ''; SDDL = '' }
        }
    }
    $dependencyInventory | Export-Csv -LiteralPath (Join-Path $backupPath 'dependency-inventory.csv') -NoTypeInformation -Encoding UTF8
    if (-not (Test-Path -LiteralPath (Join-Path $backupPath 'dependency-inventory.csv'))) { throw 'Falta inventario de dependencias internas.' }

    $records = foreach ($relative in $runtimeFiles) {
        $source = Join-Path $BackendPath $relative
        $destination = Join-Path (Join-Path $backupPath 'backend') $relative
        if (Test-Path -LiteralPath $source -PathType Leaf) {
            New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
            Copy-Item -LiteralPath $source -Destination $destination -Force
            $sourceHash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
            $backupHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
            if ($sourceHash -ne $backupHash) { throw "SHA-256 no coincide para $relative" }
            [pscustomobject]@{ RelativePath = $relative; Status = 'BACKED_UP'; SHA256 = $sourceHash }
        } else {
            [pscustomobject]@{ RelativePath = $relative; Status = 'ABSENT_PREDEPLOY'; SHA256 = '' }
        }
    }

    $envBackup = Join-Path $backupPath 'secrets\.env'
    New-Item -ItemType Directory -Path (Split-Path -Parent $envBackup) -Force | Out-Null
    Copy-Item -LiteralPath $envPath -Destination $envBackup -Force
    $envHash = (Get-FileHash -LiteralPath $envPath -Algorithm SHA256).Hash
    if ((Get-FileHash -LiteralPath $envBackup -Algorithm SHA256).Hash -ne $envHash) { throw 'SHA-256 no coincide para .env' }
    $records += [pscustomobject]@{ RelativePath = '.env'; Status = 'BACKED_UP'; SHA256 = $envHash }
    $records | Export-Csv -LiteralPath (Join-Path $backupPath 'backup-manifest.csv') -NoTypeInformation -Encoding UTF8

    if (Test-Path -LiteralPath $LegacyEnvPath -PathType Leaf) {
        $legacyBackup = Join-Path $backupPath 'secrets\python-apis.env'
        Copy-Item -LiteralPath $LegacyEnvPath -Destination $legacyBackup -Force
        $legacyHash = (Get-FileHash -LiteralPath $LegacyEnvPath -Algorithm SHA256).Hash
        if ((Get-FileHash -LiteralPath $legacyBackup -Algorithm SHA256).Hash -ne $legacyHash) { throw 'SHA-256 no coincide para C:\python-apis.env' }
        [pscustomobject]@{ Path = $LegacyEnvPath; Backup = $legacyBackup; SHA256 = $legacyHash; SDDL = (Get-Acl -LiteralPath $LegacyEnvPath).Sddl } |
            Export-Csv -LiteralPath (Join-Path $backupPath 'sensitive-env-manifest.csv') -NoTypeInformation -Encoding UTF8
    }

    if ($records.Count -ne ($runtimeFiles.Count + 1)) { throw 'El manifiesto no contiene todos los archivos esperados.' }
    if (-not (Test-Path -LiteralPath (Join-Path $backupPath 'FastAPI_IoT.task.xml'))) { throw 'Falta respaldo de tarea programada.' }
    if (-not (Test-Path -LiteralPath (Join-Path $backupPath 'openapi.before.json'))) { throw 'Falta OpenAPI previo.' }
    if (-not (Test-Path -LiteralPath (Join-Path $backupPath 'secrets\.env'))) { throw 'Falta respaldo de .env.' }
    if (-not (Test-Path -LiteralPath (Join-Path $backupPath 'acl-inventory.csv'))) { throw 'Falta inventario ACL.' }
    if (-not (Test-Path -LiteralPath (Join-Path $backupPath 'dependency-inventory.csv'))) { throw 'Falta inventario de dependencias internas.' }
    if ((Get-BroadAllowRules $backupPath).Count -gt 0) { throw 'El respaldo terminó con permisos amplios.' }

    Write-Output "Respaldo completo y protegido: $backupPath"
    Write-Output 'No se modificaron archivos del backend, .env, ACL originales, tarea, PATH ni dependencias.'
    Write-Output 'No se reinició FastAPI_IoT ni se ejecutaron POST de movimiento.'
} catch {
    Write-Error $_
    throw
}
