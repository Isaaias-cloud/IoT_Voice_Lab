#requires -Version 5.1
[CmdletBinding()]
param(
    [string] $BackendPath = 'C:\python-apis',
    [string] $CaddyPath = 'C:\caddy',
    [string] $TaskName = 'FastAPI_IoT',
    [string] $BackupRoot = 'C:\backups',
    [string] $PackagePath = 'C:\deploy_voice_ia035',
    [string] $HealthBaseUrl = 'http://127.0.0.1:8000',
    [int] $TimeoutSeconds = 10
)

$ErrorActionPreference = 'Continue'

function Write-Section([string] $Title) {
    Write-Output "`n=== $Title ==="
}

function Write-Check([string] $Name, [string] $Status, [string] $Detail = '') {
    [pscustomobject]@{ Check = $Name; Status = $Status; Detail = $Detail }
}

function Resolve-ExecutablePath([string] $Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $null }
    $trimmed = $Candidate.Trim().Trim('"')
    if (Test-Path -LiteralPath $trimmed -PathType Leaf) {
        return (Resolve-Path -LiteralPath $trimmed).Path
    }
    try {
        return (Get-Command $trimmed -ErrorAction Stop).Source
    } catch {
        return $null
    }
}

function Invoke-PythonProbe([string] $PythonPath) {
    if ([string]::IsNullOrWhiteSpace($PythonPath)) {
        return Write-Check 'Python' 'NO_DETECTADO' 'No se resolvió el ejecutable de la tarea.'
    }
    $code = "import importlib.metadata as m, sys; print('executable=' + sys.executable); print('version=' + sys.version.split()[0]); names=['fastapi','uvicorn','pydantic','python-multipart']; installed={d.metadata.get('Name','') for d in m.distributions()}; [print(n + '=' + (m.version(n) if n in installed else 'AUSENTE')) for n in names]"
    try {
        $lines = @(& $PythonPath -B -c $code 2>$null)
        if ($LASTEXITCODE -ne 0) { return Write-Check 'Python' 'ERROR' 'El ejecutable no pudo ejecutar el sondeo.' }
        return Write-Check 'Python y dependencias' 'OK' (($lines -join '; '))
    } catch {
        return Write-Check 'Python y dependencias' 'ERROR' $_.Exception.GetType().Name
    }
}

function Get-AclCheck([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        return Write-Check ("ACL " + $Path) 'AUSENTE' 'La ruta no existe.'
    }
    try {
        $acl = Get-Acl -LiteralPath $Path
        $broad = @($acl.Access | Where-Object {
            $_.AccessControlType -eq 'Allow' -and
            $_.IdentityReference.Value -match '^(Everyone|BUILTIN\\Users|NT AUTHORITY\\Authenticated Users|BUILTIN\\Guests|NT AUTHORITY\\ANONYMOUS LOGON)$'
        })
        $status = 'REVISAR'
        if ($broad.Count -gt 0) { $status = 'BROAD_ALLOW' }
        elseif ($acl.AreAccessRulesProtected) { $status = 'PROTEGIDA' }
        [pscustomobject]@{
            Check = "ACL $Path"
            Status = $status
            Detail = "Owner=$($acl.Owner); InheritanceProtected=$($acl.AreAccessRulesProtected); BroadAllow=$($broad.Count); Rules=$(@($acl.Access).Count)"
        }
    } catch {
        Write-Check ("ACL " + $Path) 'ERROR' $_.Exception.GetType().Name
    }
}

function Get-EnvPresence([string] $EnvPath) {
    $keys = @('GEMINI_API_KEY','GEMINI_MODEL','GROQ_API_KEY','GROQ_TRANSCRIPTION_MODEL','GROQ_CHAT_MODEL')
    if (-not (Test-Path -LiteralPath $EnvPath -PathType Leaf)) {
        return Write-Check 'Variables IA' 'AUSENTE' 'No se encontró .env; no se mostró contenido.'
    }
    try {
        $lines = Get-Content -LiteralPath $EnvPath
        $result = foreach ($key in $keys) {
            $found = @($lines | Where-Object { $_ -match ('^\s*' + [regex]::Escape($key) + '\s*=\s*(.+?)\s*$') })
            $present = $false
            if ($found.Count -eq 1 -and $found[0] -match ('^\s*' + [regex]::Escape($key) + '\s*=\s*(.+?)\s*$')) {
                $present = -not [string]::IsNullOrWhiteSpace($Matches[1])
            }
            "$key=" + ($(if ($present) { 'PRESENTE' } else { 'AUSENTE' }))
        }
        return Write-Check 'Variables IA' 'OK' (($result -join '; '))
    } catch {
        return Write-Check 'Variables IA' 'ERROR' $_.Exception.GetType().Name
    }
}

function Invoke-LocalGet([string] $Name, [string] $Url) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri $Url -Method Get -TimeoutSec $TimeoutSeconds
        $watch.Stop()
        return Write-Check $Name ('HTTP_' + [string]$response.StatusCode) ("ElapsedMs=$($watch.ElapsedMilliseconds); Bytes=$([Text.Encoding]::UTF8.GetByteCount([string]$response.Content))")
    } catch {
        $watch.Stop()
        $status = 'ERROR'
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) { $status = 'HTTP_' + [string]$_.Exception.Response.StatusCode.value__ }
        return Write-Check $Name $status ("ElapsedMs=$($watch.ElapsedMilliseconds); ErrorType=$($_.Exception.GetType().Name)")
    }
}

Write-Section 'Contexto de ejecución'
Write-Check 'Windows' 'INFO' ((Get-CimInstance Win32_OperatingSystem | Select-Object -ExpandProperty Caption) + '; Build=' + (Get-CimInstance Win32_OperatingSystem | Select-Object -ExpandProperty BuildNumber))
Write-Check 'Cuenta actual' 'INFO' ([Security.Principal.WindowsIdentity]::GetCurrent().Name)
Write-Check 'BackendPath' ($(if (Test-Path -LiteralPath $BackendPath) { 'PRESENTE' } else { 'AUSENTE' })) $BackendPath
Write-Check 'CaddyPath' ($(if (Test-Path -LiteralPath $CaddyPath) { 'PRESENTE' } else { 'AUSENTE' })) $CaddyPath

Write-Section 'FastAPI_IoT y ejecutables'
$task = $null
$taskInfo = $null
$taskExecute = $null
$taskPython = $null
try {
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $taskInfo = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction Stop
    $action = @($task.Actions | Select-Object -First 1)[0]
    $taskExecute = if ($action) { [string]$action.Execute } else { '' }
    $taskPython = Resolve-ExecutablePath $taskExecute
    $taskLeaf = if ($taskPython) { Split-Path -Leaf $taskPython } else { '' }
    $pythonStatus = if ($taskLeaf -match '^python(\.exe)?$') { 'TASK_EXECUTABLE' } else { 'REVISAR_WRAPPER' }
    Write-Check 'ScheduledTask' 'PRESENTE' ("State=$($task.State); User=$($task.Principal.UserId); RunLevel=$($task.Principal.RunLevel); LastRun=$($taskInfo.LastRunTime); LastResult=$($taskInfo.LastTaskResult); Execute=$taskExecute; WorkingDirectory=$($action.WorkingDirectory); PythonResolution=$pythonStatus")
} catch {
    Write-Check 'ScheduledTask' 'AUSENTE_O_ERROR' $_.Exception.GetType().Name
}
if (-not $taskPython) { $taskPython = Resolve-ExecutablePath 'python.exe' }
Invoke-PythonProbe $taskPython

$ffprobe = Resolve-ExecutablePath 'ffprobe.exe'
if ($ffprobe) {
    $version = @(& $ffprobe -version 2>$null | Select-Object -First 1)
    Write-Check 'ffprobe cuenta actual' 'PRESENTE' ("Path=$ffprobe; Version=$($version -join ' ')")
} else {
    Write-Check 'ffprobe cuenta actual' 'AUSENTE' 'No se modificó PATH ni se instaló nada.'
}
Write-Check 'ffprobe cuenta FastAPI_IoT' 'NO_VERIFICABLE' 'Ejecutar este diagnóstico bajo la misma cuenta de la tarea para certificarlo.'

Write-Section 'Procesos y servicios'
try {
    $processes = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(python|uvicorn|caddy)$' } | ForEach-Object {
        $path = ''
        try { $path = $_.Path } catch { $path = 'ACCESS_DENIED' }
        [pscustomobject]@{ Process = $_.ProcessName; Id = $_.Id; StartTime = $_.StartTime; Path = $path }
    })
    if ($processes.Count -eq 0) { Write-Check 'Procesos FastAPI/Caddy' 'NINGUNO' '' } else { $processes }
} catch { Write-Check 'Procesos FastAPI/Caddy' 'ERROR' $_.Exception.GetType().Name }
$caddyService = Get-Service -Name 'Caddy' -ErrorAction SilentlyContinue
Write-Check 'Servicio Caddy' ($(if ($caddyService) { [string]$caddyService.Status } else { 'NO_ES_SERVICIO' })) 'Se revisó también el proceso caddy.'

Write-Section 'Puertos y disco'
foreach ($port in @(80,443,8000)) {
    try {
        $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction Stop)
        if ($listeners.Count -eq 0) { Write-Check ("TCP/$port") 'LIBRE' '' }
        else {
            foreach ($listener in $listeners) {
                $processName = ''
                try { $processName = (Get-Process -Id $listener.OwningProcess -ErrorAction Stop).ProcessName } catch { $processName = 'DESCONOCIDO' }
                [pscustomobject]@{ Check = "TCP/$port"; Status = 'LISTEN'; Detail = "Address=$($listener.LocalAddress); PID=$($listener.OwningProcess); Process=$processName" }
            }
        }
    } catch {
        $fallback = @(netstat -ano -p tcp 2>$null | Select-String ("LISTENING\s+.*:" + $port + '\s'))
        if ($fallback.Count -eq 0) { Write-Check ("TCP/$port") 'LIBRE_O_NO_DISPONIBLE' 'Get-NetTCPConnection no respondió; netstat no mostró escucha.' }
        else { Write-Check ("TCP/$port") 'LISTEN_NETSTAT' (($fallback | ForEach-Object { $_.Line.Trim() }) -join '; ') }
    }
}
try {
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
    Write-Check 'Disco C:' 'OK' ("FreeGB=" + [math]::Round($disk.FreeSpace / 1GB, 2) + '; SizeGB=' + [math]::Round($disk.Size / 1GB, 2))
} catch { Write-Check 'Disco C:' 'ERROR' $_.Exception.GetType().Name }

Write-Section 'Archivos, ACL y variables'
Get-AclCheck (Join-Path $BackendPath '.env')
Get-AclCheck $BackendPath
Get-AclCheck $BackupRoot
Get-EnvPresence (Join-Path $BackendPath '.env')

Write-Section 'Health y OpenAPI locales'
Invoke-LocalGet '/health' ($HealthBaseUrl.TrimEnd('/') + '/health')
Invoke-LocalGet '/health/db' ($HealthBaseUrl.TrimEnd('/') + '/health/db')
try {
    $openapiResponse = Invoke-WebRequest -UseBasicParsing -Uri ($HealthBaseUrl.TrimEnd('/') + '/openapi.json') -Method Get -TimeoutSec $TimeoutSeconds
    $openapi = $openapiResponse.Content | ConvertFrom-Json
    $paths = @($openapi.paths.PSObject.Properties.Name)
    Write-Check 'OpenAPI' 'PRESENTE' ("Status=$($openapiResponse.StatusCode); Paths=$($paths.Count); VoiceInterpret=$(if ($paths -contains '/voice/interpret') { 'PRESENTE' } else { 'AUSENTE' }); Movimiento=$(if ($paths -contains '/vehiculos/{id_vehiculo}/comando') { 'PRESENTE' } else { 'AUSENTE' })")
} catch { Write-Check 'OpenAPI' 'ERROR' $_.Exception.GetType().Name }

Write-Section 'Compatibilidad con paquete IA-03.5'
$runtimeFiles = @(
    '.env.example', 'app\config.py', 'app\main.py', 'app\routers\voice.py',
    'app\voice_ai\__init__.py', 'app\voice_ai\audio.py', 'app\voice_ai\providers.py',
    'app\voice_ai\rate_limit.py', 'app\voice_ai\schemas.py', 'app\voice_ai\service.py',
    'requirements.txt', 'tests\test_voice_ai_unit.py'
)
$manifestPath = Join-Path $PackagePath 'SHA256SUMS.txt'
if (-not (Test-Path -LiteralPath $manifestPath)) {
    Write-Check 'Paquete' 'AUSENTE' $PackagePath
} else {
    $manifest = Get-Content -LiteralPath $manifestPath
    foreach ($relative in $runtimeFiles) {
        $manifestRelative = $relative.Replace('\','/')
        $line = $manifest | Where-Object { $_ -match ('^([0-9a-fA-F]{64})  ' + [regex]::Escape($manifestRelative) + '$') } | Select-Object -First 1
        $packageFile = Join-Path $PackagePath $relative
        $targetFile = Join-Path $BackendPath $relative
        if (-not $line -or -not (Test-Path -LiteralPath $packageFile)) { Write-Check $relative 'PAQUETE_INCOMPLETO' ''; continue }
        $expected = ([regex]::Match($line, '^([0-9a-fA-F]{64})')).Groups[1].Value
        if (-not (Test-Path -LiteralPath $targetFile)) { Write-Check $relative 'TARGET_AUSENTE' ("Expected=$expected"); continue }
        $actual = (Get-FileHash -LiteralPath $targetFile -Algorithm SHA256).Hash
        Write-Check $relative ($(if ($actual -ieq $expected) { 'MATCH' } else { 'DIFF' })) ("Expected=$expected; Actual=$actual")
    }
}

Write-Output "`nDiagnóstico terminado: solo lectura. No se modificaron archivos, ACL, servicios, tareas, PATH ni dependencias. No se ejecutaron POST de movimiento ni consultas directas a RDS."
