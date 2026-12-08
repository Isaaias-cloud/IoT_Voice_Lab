#requires -Version 5.1
[CmdletBinding()]
param(
    [string] $BackendPath = 'C:\python-apis',
    [string] $CaddyPath = 'C:\caddy',
    [string] $TaskName = 'FastAPI_IoT',
    [string] $BackupRoot = 'C:\backups',
    [string] $PackagePath = 'C:\deploy_voice_ia035',
    [string] $BaselinePath = '',
    [string] $PythonPath = 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe',
    [string] $HealthBaseUrl = 'http://127.0.0.1:8000',
    [int] $TimeoutSeconds = 10
)

$ErrorActionPreference = 'Continue'
$script:SelectedPythonPath = $null
$script:IntermediaryPythonCandidate = $null
$script:IntermediaryStatus = 'NO_VERIFICABLE'

function Write-Section([string] $Title) {
    Write-Output "`n=== $Title ==="
}

function Write-Check([string] $Name, [string] $Status, [string] $Detail = '') {
    "CHECK=$Name; STATUS=$Status; DETAIL=$Detail"
}

function Resolve-SafePythonPath([string] $Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $null }
    $trimmed = $Candidate.Trim().Trim('"')
    if ($trimmed -match '(?i)\.(bat|cmd|ps1)$') { return $null }
    $leaf = Split-Path -Leaf $trimmed
    if ($leaf -notmatch '(?i)^python(?:\d+(?:\.\d+)*)?\.exe$') { return $null }
    if (-not (Test-Path -LiteralPath $trimmed -PathType Leaf)) { return $null }
    return (Resolve-Path -LiteralPath $trimmed).Path
}

function Test-PythonExecutable([string] $Candidate) {
    $resolved = Resolve-SafePythonPath $Candidate
    if (-not $resolved) {
        return Write-Check 'PythonPath' 'NO_VERIFICABLE' 'No se ejecutó el valor: requiere un python.exe existente; BAT/CMD/PS1 nunca se ejecutan.'
    }
    $code = "import sys; print(sys.executable); print(sys.version.split()[0])"
    try {
        $lines = @(& $resolved -B -c $code 2>$null)
        if ($LASTEXITCODE -ne 0 -or $lines.Count -lt 2) {
            return Write-Check 'PythonPath' 'NO_VERIFICABLE' "No se pudo demostrar que es Python: Path=$resolved"
        }
        $reported = $lines[0].Trim()
        $version = $lines[1].Trim()
        $samePath = $reported.TrimEnd('\') -ieq $resolved.TrimEnd('\')
        if (-not $samePath) {
            return Write-Check 'PythonPath' 'NO_VERIFICABLE' "El ejecutable reportó otra ruta; Selected=$resolved; Reported=$reported"
        }
        $script:SelectedPythonPath = $resolved
        return Write-Check 'PythonPath' 'PYTHON_VALIDO' "Path=$resolved; Version=$version"
    } catch {
        return Write-Check 'PythonPath' 'NO_VERIFICABLE' "Path=$resolved; ErrorType=$($_.Exception.GetType().Name)"
    }
}

function Read-Intermediary([string] $Path) {
    $script:IntermediaryPythonCandidate = $null
    $script:IntermediaryStatus = 'NO_VERIFICABLE'
    if ([string]::IsNullOrWhiteSpace($Path)) { return Write-Check 'Intermediario FastAPI_IoT' 'NO_VERIFICABLE' 'La tarea no expuso Execute.' }
    $resolved = $Path.Trim().Trim('"')
    if ($resolved -notmatch '(?i)\.(bat|cmd|ps1)$') {
        $script:IntermediaryStatus = 'NO_APLICA'
        return Write-Check 'Intermediario FastAPI_IoT' 'NO_APLICA' 'Execute no es BAT, CMD ni PS1.'
    }
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
        return Write-Check 'Intermediario FastAPI_IoT' 'NO_VERIFICABLE' "No existe el wrapper: $resolved"
    }
    try {
        $raw = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $resolved).Path)
        $matches = [regex]::Matches($raw, '(?i)([A-Z]:\\[^"' + "'" + '\r\n]*\\python(?:\d+(?:\.\d+)*)?\.exe)')
        $candidate = $null
        foreach ($match in $matches) {
            $safe = Resolve-SafePythonPath $match.Groups[1].Value
            if ($safe) { $candidate = $safe; break }
        }
        $status = if ($candidate) { 'WRAPPER_LEIDO_CANDIDATO' } else { 'WRAPPER_LEIDO_SIN_CANDIDATO' }
        $script:IntermediaryPythonCandidate = $candidate
        $script:IntermediaryStatus = $status
        $detail = "Path=$resolved; ReadOnly=YES; Candidate=" + $(if ($candidate) { $candidate } else { 'NONE' }) + '; Content=NOT_SHOWN'
        return Write-Check 'Intermediario FastAPI_IoT' $status $detail
    } catch {
        return Write-Check 'Intermediario FastAPI_IoT' 'NO_VERIFICABLE' "Path=$resolved; ErrorType=$($_.Exception.GetType().Name)"
    }
}

function Get-TaskEvidence {
    try {
        $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
        $info = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction Stop
        $action = @($task.Actions | Select-Object -First 1)[0]
        $execute = if ($action) { [string]$action.Execute } else { '' }
        $wrapper = Read-Intermediary $execute
        $direct = Resolve-SafePythonPath $execute
        $candidates = @()
        if ($direct) { $candidates += $direct }
        if ($script:IntermediaryPythonCandidate) { $candidates += $script:IntermediaryPythonCandidate }
        if ($PythonPath) { $candidates += $PythonPath }
        $candidate = $candidates | Select-Object -First 1
        $taskStatus = if ($direct) { 'DIRECT_PYTHON' } elseif ($script:IntermediaryStatus -eq 'WRAPPER_LEIDO_CANDIDATO') { 'WRAPPER_READ_ONLY' } else { 'WRAPPER_OR_UNKNOWN' }
        $taskDetail = "State=$($task.State); User=$($task.Principal.UserId); RunLevel=$($task.Principal.RunLevel); LastRun=$($info.LastRunTime); LastResult=$($info.LastTaskResult); Execute=$execute; WorkingDirectory=$($action.WorkingDirectory); Arguments=NOT_SHOWN; Resolution=$taskStatus"
        Write-Check 'ScheduledTask' 'PRESENTE' $taskDetail
        $wrapper
        Test-PythonExecutable $candidate
    } catch {
        Write-Check 'ScheduledTask' 'AUSENTE_O_ERROR' $_.Exception.GetType().Name
        Test-PythonExecutable $PythonPath
    }
}

function Get-FastApiProcessEvidence {
    try {
        $processes = @(Get-CimInstance Win32_Process -Filter "Name='python.exe'" -ErrorAction Stop)
        $found = $false
        foreach ($process in $processes) {
            $commandLine = [string]$process.CommandLine
            if ([string]::IsNullOrWhiteSpace($commandLine)) { continue }
            $isBackend = $commandLine -match [regex]::Escape($BackendPath) -or $commandLine -match '(?i)(uvicorn|fastapi|app\.main)'
            if (-not $isBackend) { continue }
            $found = $true
            $processPath = [string]$process.ExecutablePath
            $status = if ($script:SelectedPythonPath -and $processPath -and ($processPath -ieq $script:SelectedPythonPath)) { 'PYTHON_PATH_MATCH' } else { 'NO_VERIFICABLE' }
            Write-Check ("FastAPI process PID=$($process.ProcessId)") $status "ExecutablePath=$processPath; Arguments=NOT_SHOWN; CommandLine=NOT_SHOWN"
        }
        if (-not $found) { Write-Check 'FastAPI active process' 'NO_VERIFICABLE' 'No se encontró un proceso Python identificable sin mostrar argumentos.' }
    } catch {
        Write-Check 'FastAPI active process' 'NO_VERIFICABLE' "No se pudo inspeccionar Win32_Process: $($_.Exception.GetType().Name)"
    }
}

function Get-Sid([object] $IdentityReference) {
    try { return $IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value }
    catch {
        $raw = [string]$IdentityReference
        if ($raw -match '^S-\d-\d+-.+') { return $raw }
        return 'SID_UNRESOLVED'
    }
}

function Get-AclAssessment([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return Write-Check ("ACL $Path") 'AUSENTE' 'La ruta no existe; no se leyó contenido.' }
    try {
        $acl = Get-Acl -LiteralPath $Path
        $broadSids = @('S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-32-546','S-1-5-7')
        $allowBroad = 0; $denyBroad = 0; $allowRead = 0; $allowWrite = 0; $allowDelete = 0; $allowAcl = 0; $inherited = 0; $unresolved = 0
        foreach ($rule in @($acl.Access)) {
            $sid = Get-Sid $rule.IdentityReference
            if ($sid -eq 'SID_UNRESOLVED') { $unresolved++ }
            $rights = [Security.AccessControl.FileSystemRights]$rule.FileSystemRights
            $isBroad = $broadSids -contains $sid
            $isAllow = $rule.AccessControlType -eq 'Allow'
            if ($rule.IsInherited) { $inherited++ }
            if ($isBroad -and $isAllow) { $allowBroad++ }
            if ($isBroad -and -not $isAllow) { $denyBroad++ }
            if ($isAllow -and (($rights -band [Security.AccessControl.FileSystemRights]::ReadData) -ne 0 -or ($rights -band [Security.AccessControl.FileSystemRights]::Read) -ne 0)) { $allowRead++ }
            if ($isAllow -and (($rights -band [Security.AccessControl.FileSystemRights]::WriteData) -ne 0 -or ($rights -band [Security.AccessControl.FileSystemRights]::Modify) -ne 0)) { $allowWrite++ }
            if ($isAllow -and (($rights -band [Security.AccessControl.FileSystemRights]::Delete) -ne 0 -or ($rights -band [Security.AccessControl.FileSystemRights]::FullControl) -ne 0)) { $allowDelete++ }
            if ($isAllow -and (($rights -band [Security.AccessControl.FileSystemRights]::ChangePermissions) -ne 0 -or ($rights -band [Security.AccessControl.FileSystemRights]::TakeOwnership) -ne 0 -or ($rights -band [Security.AccessControl.FileSystemRights]::FullControl) -ne 0)) { $allowAcl++ }
        }
        $detail = "Owner=$($acl.Owner); Protected=$($acl.AreAccessRulesProtected); InheritedRules=$inherited; AllowBroad=$allowBroad; DenyBroad=$denyBroad; AllowRead=$allowRead; AllowWrite=$allowWrite; AllowDelete=$allowDelete; AllowChangeAcl=$allowAcl; SIDUnresolved=$unresolved; EffectiveAccess=NOT_COMPUTED"
        return [pscustomobject]@{ Check = "ACL $Path"; Status = 'REQUIERE_REVISION'; Detail = $detail }
    } catch {
        Write-Check ("ACL $Path") 'REQUIERE_REVISION' "No se pudo determinar ACL efectiva: $($_.Exception.GetType().Name)"
    }
}

function Get-EnvStates([string] $EnvPath) {
    $keys = @('GEMINI_API_KEY','GEMINI_MODEL','GROQ_API_KEY','GROQ_TRANSCRIPTION_MODEL','GROQ_CHAT_MODEL','VOICE_FFPROBE_PATH')
    if (-not (Test-Path -LiteralPath $EnvPath -PathType Leaf)) { return Write-Check 'Variables IA' 'AUSENTE' 'No existe .env; contenido no mostrado.' }
    try { $raw = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $EnvPath).Path) } catch { return Write-Check 'Variables IA' 'REQUIERE_REVISION' $_.Exception.GetType().Name }
    foreach ($key in $keys) {
        $matches = [regex]::Matches($raw, '(?m)^\s*' + [regex]::Escape($key) + '\s*=\s*(?<value>[^\r\n]*)')
        if ($matches.Count -eq 0) { Write-Check $key 'AUSENTE' 'Value=NOT_SHOWN'; continue }
        if ($matches.Count -gt 1) { Write-Check $key 'DUPLICADA' ("Count=$($matches.Count); Value=NOT_SHOWN"); continue }
        if ([string]::IsNullOrWhiteSpace($matches[0].Groups['value'].Value)) { Write-Check $key 'VACIA' 'Value=NOT_SHOWN' }
        else { Write-Check $key 'CONFIGURADA' 'Value=NOT_SHOWN' }
    }
}

function Resolve-PathValue([string] $Name, [string] $PathValue) {
    if ([string]::IsNullOrWhiteSpace($PathValue)) { return $null }
    if ([IO.Path]::IsPathRooted($PathValue) -and (Test-Path -LiteralPath $PathValue -PathType Leaf)) { return (Resolve-Path -LiteralPath $PathValue).Path }
    foreach ($directory in ($PathValue -split ';')) {
        if ([string]::IsNullOrWhiteSpace($directory)) { continue }
        $candidate = Join-Path $directory $Name
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return (Resolve-Path -LiteralPath $candidate).Path }
    }
    return $null
}

function Get-FfprobeEvidence([string] $EnvPath) {
    $current = Resolve-PathValue 'ffprobe.exe' ([Environment]::GetEnvironmentVariable('Path','Process'))
    $system = Resolve-PathValue 'ffprobe.exe' ([Environment]::GetEnvironmentVariable('Path','Machine'))
    if ($current) {
        $version = @(& $current -version 2>$null | Select-Object -First 1)
        Write-Check 'ffprobe cuenta actual' 'PRESENTE' "Path=$current; Version=$($version -join ' ')"
    } else { Write-Check 'ffprobe cuenta actual' 'AUSENTE' 'No está en el PATH del proceso diagnóstico.' }
    Write-Check 'ffprobe PATH sistema' ($(if ($system) { 'PRESENTE' } else { 'AUSENTE' })) ($(if ($system) { "Path=$system" } else { 'No está en el PATH de Machine.' }))
    $config = $null; $matches = @()
    if (Test-Path -LiteralPath $EnvPath -PathType Leaf) {
        try {
            $raw = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $EnvPath).Path)
            $matches = [regex]::Matches($raw, '(?m)^\s*VOICE_FFPROBE_PATH\s*=\s*(?<value>[^\r\n]*)')
            if ($matches.Count -eq 1) { $config = $matches[0].Groups['value'].Value.Trim() }
        } catch { Write-Check 'ffprobe configuración' 'REQUIERE_REVISION' $_.Exception.GetType().Name }
    }
    if ($matches.Count -gt 1) { Write-Check 'ffprobe configuración' 'DUPLICADA' 'VOICE_FFPROBE_PATH; Value=NOT_SHOWN' }
    elseif ([string]::IsNullOrWhiteSpace($config)) { Write-Check 'ffprobe configuración' 'AUSENTE_O_VACIA' 'VOICE_FFPROBE_PATH; Value=NOT_SHOWN' }
    else {
        $configured = if ([IO.Path]::IsPathRooted($config)) { Resolve-PathValue 'ffprobe.exe' $config } else { Resolve-PathValue 'ffprobe.exe' ([Environment]::GetEnvironmentVariable('Path','Process')) }
        Write-Check 'ffprobe configuración' ($(if ($configured) { 'RESUELTA_CUENTA_ACTUAL' } else { 'NO_RESUELTA' })) 'VOICE_FFPROBE_PATH; Value=NOT_SHOWN'
    }
    Write-Check 'ffprobe proceso productivo' 'NO_VERIFICABLE' 'El PATH del proceso FastAPI no se certifica desde otra cuenta ni iniciando el backend.'
}

function Invoke-LocalGet([string] $Name, [string] $Url) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri $Url -Method Get -TimeoutSec $TimeoutSeconds
        $watch.Stop(); Write-Check $Name ('HTTP_' + [string]$response.StatusCode) "ElapsedMs=$($watch.ElapsedMilliseconds); Bytes=$([Text.Encoding]::UTF8.GetByteCount([string]$response.Content))"
    } catch {
        $watch.Stop(); $status = 'ERROR'; if ($_.Exception.Response -and $_.Exception.Response.StatusCode) { $status = 'HTTP_' + [string]$_.Exception.Response.StatusCode.value__ }
        Write-Check $Name $status "ElapsedMs=$($watch.ElapsedMilliseconds); ErrorType=$($_.Exception.GetType().Name)"
    }
}

function Get-ManifestEntries([string] $ManifestPath) {
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) { return @() }
    foreach ($line in Get-Content -LiteralPath $ManifestPath) {
        if ($line -match '^([0-9a-fA-F]{64})  (.+)$') { [pscustomobject]@{ Expected = $Matches[1].ToLowerInvariant(); Relative = $Matches[2].Replace('/','\') } }
    }
}

function Test-PackageIntegrity {
    $manifestPath = Join-Path $PackagePath 'SHA256SUMS.txt'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { return Write-Check 'PACKAGE SHA256SUMS.txt' 'PACKAGE_FILE_MISSING' 'No existe manifiesto.' }
    $manifestHash = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash
    Write-Check 'PACKAGE SHA256SUMS.txt' 'PACKAGE_MATCH' "ManifestHash=$manifestHash; SelfHash=NOT_LISTED"
    foreach ($entry in Get-ManifestEntries $manifestPath) {
        $file = Join-Path $PackagePath $entry.Relative
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { Write-Check ("PACKAGE $($entry.Relative)") 'PACKAGE_FILE_MISSING' ''; continue }
        $actual = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
        Write-Check ("PACKAGE $($entry.Relative)") ($(if ($actual -eq $entry.Expected) { 'PACKAGE_MATCH' } else { 'PACKAGE_HASH_MISMATCH' })) "Expected=$($entry.Expected); Actual=$actual"
    }
}

function Test-TargetCompatibility {
    $runtimeFiles = @(
        '.env.example', 'app\config.py', 'app\main.py', 'app\routers\voice.py',
        'app\voice_ai\__init__.py', 'app\voice_ai\audio.py', 'app\voice_ai\providers.py',
        'app\voice_ai\rate_limit.py', 'app\voice_ai\schemas.py', 'app\voice_ai\service.py',
        'requirements.txt', 'tests\test_voice_ai_unit.py'
    )
    $entries = @{}
    foreach ($entry in Get-ManifestEntries (Join-Path $PackagePath 'SHA256SUMS.txt')) { $entries[$entry.Relative] = $entry.Expected }
    foreach ($relative in $runtimeFiles) {
        $packageRelative = $relative.Replace('\','/')
        $packageHash = $null
        if ($entries.ContainsKey($relative)) { $packageHash = $entries[$relative] }
        elseif ($entries.ContainsKey($packageRelative)) { $packageHash = $entries[$packageRelative] }
        $target = Join-Path $BackendPath $relative
        $packageFile = Join-Path $PackagePath $relative
        $baselineFile = if ($BaselinePath) { Join-Path $BaselinePath $relative } else { $null }
        if (-not $packageHash -or -not (Test-Path -LiteralPath $packageFile -PathType Leaf)) { Write-Check ("TARGET $relative") 'PACKAGE_FILE_MISSING' ''; continue }
        $targetExists = Test-Path -LiteralPath $target -PathType Leaf
        $baselineExists = $baselineFile -and (Test-Path -LiteralPath $baselineFile -PathType Leaf)
        if (-not $targetExists) { Write-Check ("TARGET $relative") 'TARGET_FILE_MISSING' "PackageHash=$packageHash; BaselineExists=$baselineExists"; continue }
        $targetHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($targetHash -eq $packageHash) {
            if ($baselineExists) {
                $baselineHash = (Get-FileHash -LiteralPath $baselineFile -Algorithm SHA256).Hash.ToLowerInvariant()
                $status = if ($baselineHash -eq $targetHash) { 'TARGET_MATCH_BASELINE' } else { 'TARGET_MATCH_NEW' }
                Write-Check ("TARGET $relative") $status "Target=$targetHash; Package=$packageHash; Baseline=$baselineHash"
            } elseif ($BaselinePath) { Write-Check ("TARGET $relative") 'TARGET_NEW_FILE' "Target=$targetHash; Package=$packageHash; BaselineFile=ABSENT" }
            else { Write-Check ("TARGET $relative") 'TARGET_MATCH_NEW' "Target=$targetHash; Baseline=NOT_PROVIDED" }
        } elseif ($baselineExists -and ((Get-FileHash -LiteralPath $baselineFile -Algorithm SHA256).Hash.ToLowerInvariant() -eq $targetHash)) {
            Write-Check ("TARGET $relative") 'TARGET_MATCH_BASELINE' "Target=$targetHash; Package=$packageHash"
        } else {
            Write-Check ("TARGET $relative") 'TARGET_UNEXPECTED_DIFF' "Target=$targetHash; Package=$packageHash; Baseline=$(if ($baselineExists) { 'AVAILABLE_BUT_DIFFERENT' } else { 'NOT_PROVIDED' }); ReviewOnly=YES"
        }
    }
}

Write-Section 'Contexto de ejecución'
try { $os = Get-CimInstance Win32_OperatingSystem; Write-Check 'Windows' 'INFO' "$($os.Caption); Build=$($os.BuildNumber)" } catch { Write-Check 'Windows' 'NO_VERIFICABLE' $_.Exception.GetType().Name }
Write-Check 'Cuenta actual' 'INFO' ([Security.Principal.WindowsIdentity]::GetCurrent().Name)
Write-Check 'BackendPath' ($(if (Test-Path -LiteralPath $BackendPath) { 'PRESENTE' } else { 'AUSENTE' })) $BackendPath
Write-Check 'CaddyPath' ($(if (Test-Path -LiteralPath $CaddyPath) { 'PRESENTE' } else { 'AUSENTE' })) $CaddyPath

Write-Section 'Tarea, Python y proceso activo'
Get-TaskEvidence
Get-FastApiProcessEvidence

Write-Section 'FFprobe'
Get-FfprobeEvidence (Join-Path $BackendPath '.env')

Write-Section 'Procesos y servicios'
try {
    $processes = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(python|uvicorn|caddy)$' })
    if ($processes.Count -eq 0) { Write-Check 'Procesos FastAPI/Caddy' 'NINGUNO' '' }
    foreach ($process in $processes) {
        $path = ''; try { $path = $process.Path } catch { $path = 'ACCESS_DENIED' }
        Write-Check ("Process $($process.ProcessName) PID=$($process.Id)") 'PRESENTE' "Path=$path; StartTime=$($process.StartTime); Arguments=NOT_SHOWN"
    }
} catch { Write-Check 'Procesos FastAPI/Caddy' 'NO_VERIFICABLE' $_.Exception.GetType().Name }
$caddyService = Get-Service -Name 'Caddy' -ErrorAction SilentlyContinue
Write-Check 'Servicio Caddy' ($(if ($caddyService) { [string]$caddyService.Status } else { 'NO_ES_SERVICIO' })) 'No se cambiaron servicios.'

Write-Section 'Puertos y disco'
foreach ($port in @(80,443,8000)) {
    try {
        $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction Stop)
        if ($listeners.Count -eq 0) { Write-Check ("TCP/$port") 'LIBRE' '' }
        foreach ($listener in $listeners) {
            $name = 'DESCONOCIDO'; try { $name = (Get-Process -Id $listener.OwningProcess -ErrorAction Stop).ProcessName } catch { }
            Write-Check ("TCP/$port") 'LISTEN' "Address=$($listener.LocalAddress); PID=$($listener.OwningProcess); Process=$name"
        }
    } catch {
        $fallback = @(netstat -ano -p tcp 2>$null | Select-String ("LISTENING\s+.*:" + $port + '\s'))
        if ($fallback.Count -eq 0) { Write-Check ("TCP/$port") 'LIBRE_O_NO_DISPONIBLE' 'Get-NetTCPConnection falló; netstat no mostró escucha.' }
        else { Write-Check ("TCP/$port") 'LISTEN_NETSTAT' (($fallback | ForEach-Object { $_.Line.Trim() }) -join '; ') }
    }
}
try { $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"; Write-Check 'Disco C:' 'OK' "FreeGB=$([math]::Round($disk.FreeSpace / 1GB, 2)); SizeGB=$([math]::Round($disk.Size / 1GB, 2))" } catch { Write-Check 'Disco C:' 'NO_VERIFICABLE' $_.Exception.GetType().Name }

Write-Section 'ACL por SID'
Get-AclAssessment (Join-Path $BackendPath '.env')
Get-AclAssessment $BackendPath
Get-AclAssessment $BackupRoot
if (Test-Path -LiteralPath $BackupRoot -PathType Container) {
    foreach ($envBackup in @(Get-ChildItem -LiteralPath $BackupRoot -Recurse -Force -File -Filter '.env' -ErrorAction SilentlyContinue)) { Get-AclAssessment $envBackup.FullName }
}

Write-Section 'Variables IA sin valores'
Get-EnvStates (Join-Path $BackendPath '.env')

Write-Section 'Health y OpenAPI locales'
Invoke-LocalGet '/health' ($HealthBaseUrl.TrimEnd('/') + '/health')
Invoke-LocalGet '/health/db' ($HealthBaseUrl.TrimEnd('/') + '/health/db')
try {
    $response = Invoke-WebRequest -UseBasicParsing -Uri ($HealthBaseUrl.TrimEnd('/') + '/openapi.json') -Method Get -TimeoutSec $TimeoutSeconds
    $doc = $response.Content | ConvertFrom-Json; $paths = @($doc.paths.PSObject.Properties.Name)
    Write-Check 'OpenAPI' 'PRESENTE' "Status=$($response.StatusCode); Paths=$($paths.Count); VoiceInterpret=$(if ($paths -contains '/voice/interpret') { 'PRESENTE' } else { 'AUSENTE' }); Movimiento=$(if ($paths -contains '/vehiculos/{id_vehiculo}/comando') { 'PRESENTE' } else { 'AUSENTE' })"
} catch { Write-Check 'OpenAPI' 'NO_VERIFICABLE' $_.Exception.GetType().Name }

Write-Section 'A Integridad del paquete'
Test-PackageIntegrity

Write-Section 'B/C Estado target y baseline'
Test-TargetCompatibility

Write-Output "`nDiagnóstico terminado: solo lectura. No se ejecutaron BAT, CMD o PS1 intermediarios; no se modificaron archivos, ACL, servicios, tareas, PATH ni dependencias; no se ejecutaron POST de movimiento ni consultas directas a RDS."
