#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory = $true)]
    [string] $BackendPath,
    [Parameter(Mandatory = $true)]
    [string] $BackupPath,
    [string] $TaskName = 'FastAPI_IoT',
    [string] $HealthBaseUrl = 'http://127.0.0.1:8000',
    [string] $PythonPath = '',
    [switch] $StartAfterRollback
)

$ErrorActionPreference = 'Stop'

function Get-SidValue($IdentityReference) {
    try { return $IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value }
    catch { return 'SID_UNRESOLVED' }
}

function Get-BroadAllowRules([string] $Path) {
    $broadSids = @('S-1-1-0', 'S-1-5-11', 'S-1-5-32-545', 'S-1-5-32-546', 'S-1-5-7')
    $acl = Get-Acl -LiteralPath $Path
    @($acl.Access | Where-Object { $_.AccessControlType -eq 'Allow' -and $broadSids -contains (Get-SidValue $_.IdentityReference) })
}

function Resolve-SafePythonPath([string] $Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $null }
    $trimmed = $Candidate.Trim().Trim('"')
    if ($trimmed -match '(?i)\.(bat|cmd|ps1)$') { return $null }
    if ((Split-Path -Leaf $trimmed) -notmatch '(?i)^python(?:\d+(?:\.\d+)*)?\.exe$') { return $null }
    if (-not (Test-Path -LiteralPath $trimmed -PathType Leaf)) { return $null }
    return (Resolve-Path -LiteralPath $trimmed).Path
}

function Set-Sddl([string] $Path, [string] $Sddl) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $item = Get-Item -LiteralPath $Path
    if ($item.PSIsContainer) {
        $security = New-Object Security.AccessControl.DirectorySecurity
    } else {
        $security = New-Object Security.AccessControl.FileSecurity
    }
    $security.SetSecurityDescriptorSddlForm($Sddl)
    Set-Acl -LiteralPath $Path -AclObject $security
}

function Invoke-LocalGet([string] $Name, [string] $Url) {
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri $Url -Method Get -TimeoutSec 10
        [pscustomobject]@{ Check = $Name; Status = 'HTTP_' + [string]$response.StatusCode; Detail = '' }
    } catch {
        $status = 'ERROR'
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) { $status = 'HTTP_' + [string]$_.Exception.Response.StatusCode.value__ }
        [pscustomobject]@{ Check = $Name; Status = $status; Detail = $_.Exception.GetType().Name }
    }
}

$resolvedBackend = (Resolve-Path -LiteralPath $BackendPath).Path
$resolvedBackup = (Resolve-Path -LiteralPath $BackupPath).Path
if (-not (Test-Path -LiteralPath (Join-Path $resolvedBackup 'backup-manifest.csv') -PathType Leaf)) { throw 'El respaldo no contiene backup-manifest.csv.' }
if (-not (Test-Path -LiteralPath (Join-Path $resolvedBackup 'secrets\.env') -PathType Leaf)) { throw 'El respaldo no contiene .env.' }
if (-not (Test-Path -LiteralPath (Join-Path $resolvedBackup 'FastAPI_IoT.task.xml') -PathType Leaf)) { throw 'El respaldo no contiene la tarea FastAPI_IoT.' }
if ((Get-BroadAllowRules $resolvedBackup).Count -gt 0) { throw 'El respaldo contiene permisos Allow amplios; no se usa para rollback.' }
foreach ($sensitive in @(Get-ChildItem -LiteralPath (Join-Path $resolvedBackup 'secrets') -File -ErrorAction SilentlyContinue)) {
    if ((Get-BroadAllowRules $sensitive.FullName).Count -gt 0) { throw "El respaldo sensible contiene permisos Allow amplios: $($sensitive.Name)" }
}

$resolvedPython = Resolve-SafePythonPath $PythonPath
if ($PythonPath -and -not $resolvedPython) { throw 'PythonPath no es un python.exe válido; no se ejecutó ningún intérprete.' }

if (-not $PSCmdlet.ShouldProcess($resolvedBackend, 'Restaurar backend, .env, ACL y tarea FastAPI_IoT')) { return }

try {
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $wasRunning = [string]$task.State -eq 'Running'
    if ($wasRunning) {
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction Stop
        Start-Sleep -Seconds 2
    }

    $manifest = Import-Csv -LiteralPath (Join-Path $resolvedBackup 'backup-manifest.csv')
    foreach ($entry in $manifest) {
        if ($entry.RelativePath -eq '.env') { continue }
        $target = Join-Path $resolvedBackend $entry.RelativePath
        $source = Join-Path (Join-Path $resolvedBackup 'backend') $entry.RelativePath
        if ($entry.Status -eq 'BACKED_UP') {
            New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
            Copy-Item -LiteralPath $source -Destination $target -Force
            $hash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
            if ($hash -ne $entry.SHA256) { throw "SHA-256 no coincide después de restaurar $($entry.RelativePath)" }
        } elseif ($entry.Status -eq 'ABSENT_PREDEPLOY' -and (Test-Path -LiteralPath $target)) {
            Remove-Item -LiteralPath $target -Force
        }
    }

    Copy-Item -LiteralPath (Join-Path $resolvedBackup 'secrets\.env') -Destination (Join-Path $resolvedBackend '.env') -Force
    $envHash = (Get-FileHash -LiteralPath (Join-Path $resolvedBackend '.env') -Algorithm SHA256).Hash
    $envEntry = $manifest | Where-Object { $_.RelativePath -eq '.env' } | Select-Object -First 1
    if ($envHash -ne $envEntry.SHA256) { throw 'SHA-256 no coincide después de restaurar .env.' }

    $taskXml = Get-Content -LiteralPath (Join-Path $resolvedBackup 'FastAPI_IoT.task.xml') -Raw
    Register-ScheduledTask -TaskName $TaskName -Xml $taskXml -Force | Out-Null

    if (Test-Path -LiteralPath (Join-Path $resolvedBackup 'acl-backend.sddl')) {
        Set-Sddl $resolvedBackend (Get-Content -LiteralPath (Join-Path $resolvedBackup 'acl-backend.sddl') -Raw)
    }
    if (Test-Path -LiteralPath (Join-Path $resolvedBackup 'acl-env.sddl')) {
        Set-Sddl (Join-Path $resolvedBackend '.env') (Get-Content -LiteralPath (Join-Path $resolvedBackup 'acl-env.sddl') -Raw)
    }

    if ($resolvedPython) {
        $version = & $resolvedPython -c "import sys; print(sys.version.split()[0])"
        if ($LASTEXITCODE -ne 0) { throw 'No se pudo validar Python después del rollback.' }
        Write-Output "Python validado para rollback: $version"
    }

    if ($StartAfterRollback) {
        Start-ScheduledTask -TaskName $TaskName -ErrorAction Stop
        Start-Sleep -Seconds 2
        Invoke-LocalGet '/health' ($HealthBaseUrl.TrimEnd('/') + '/health')
        Invoke-LocalGet '/health/db' ($HealthBaseUrl.TrimEnd('/') + '/health/db')
    } else {
        Write-Output 'FastAPI_IoT permanece detenido; use -StartAfterRollback solo con autorización explícita.'
    }

    $before = Get-Content -LiteralPath (Join-Path $resolvedBackup 'openapi.before.json') -Raw | ConvertFrom-Json
    if ($StartAfterRollback) {
        $afterResponse = Invoke-WebRequest -UseBasicParsing -Uri ($HealthBaseUrl.TrimEnd('/') + '/openapi.json') -Method Get -TimeoutSec 10
        $after = $afterResponse.Content | ConvertFrom-Json
        $beforePaths = @($before.paths.PSObject.Properties.Name | Sort-Object)
        $afterPaths = @($after.paths.PSObject.Properties.Name | Sort-Object)
        $samePaths = (@($beforePaths) -join "`n") -eq (@($afterPaths) -join "`n")
        [pscustomobject]@{ Check = 'OpenAPI paths'; Status = $(if ($samePaths) { 'MATCH' } else { 'DIFF' }); Detail = "Before=$($beforePaths.Count); After=$($afterPaths.Count)" }
    } else {
        Write-Output 'OpenAPI posterior no se consultó porque la tarea no fue iniciada.'
    }
    Write-Output 'Rollback terminado. No se desinstalaron dependencias compartidas ni se restauraron ACL de respaldos nuevos.'
} catch {
    Write-Error $_
    throw
}
