#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $PackagePath,
    [Parameter(Mandatory = $true)] [ValidatePattern('^[0-9A-Fa-f]{64}$')] [string] $ManifestSha256
)

$ErrorActionPreference = 'Stop'
$root = Join-Path $env:TEMP ('IA0368-integral-' + [guid]::NewGuid().ToString('N'))
$taskName = 'IA0368_Test_' + [guid]::NewGuid().ToString('N')
$python = (Get-Command python.exe -ErrorAction Stop).Source
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$prepare = Join-Path $PSScriptRoot 'prepare-ec2-backup.ps1'
$configure = Join-Path $PSScriptRoot 'configure-voice-keys.ps1'
$harden = Join-Path $PSScriptRoot 'harden-ec2-acl.ps1'
$rollback = Join-Path $PSScriptRoot 'rollback-ec2-voice.ps1'
$sid = ([Security.Principal.WindowsIdentity]::GetCurrent()).User.Value
$oldEnvHash = $null
$taskCreated = $false
$serverProcess = $null

function Q([string] $Value) { return "'" + $Value.Replace("'", "''") + "'" }
function Invoke-ChildScript([string] $Path, [hashtable] $Arguments) {
    $parts = @('&', (Q $Path))
    foreach ($key in $Arguments.Keys) {
        $value = $Arguments[$key]
        if ($value -is [bool] -and $value) { $parts += ('-' + $key) }
        elseif ($null -ne $value -and [string]$value -ne '') { $parts += ('-' + $key); $parts += (Q ([string]$value)) }
    }
    $parts += '-Confirm:$false'
    $command = $parts -join ' '
    $output = @(& powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1)
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = (($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine) }
}
function Assert([bool] $Condition, [string] $Message) { if (-not $Condition) { throw $Message } }
function Expect-Failure($Result, [string] $Label) { Assert ($Result.ExitCode -ne 0) "$Label no falló como se esperaba."; Write-Output "CASE=$Label; RESULT=EXPECTED_FAILURE" }
function Assert-NoSecret([string] $Text) {
    Assert (-not $Text.Contains('IA0368_TEST_GEMINI_KEY')) 'La salida expuso la clave Gemini de prueba.'
    Assert (-not $Text.Contains('IA0368_TEST_GROQ_KEY')) 'La salida expuso la clave Groq de prueba.'
}
function Set-PrivateAcl([string] $Path, [bool] $Container) {
    & icacls.exe $Path /inheritance:d /q | Out-Null
    foreach ($broad in @('S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-32-546','S-1-5-7')) { & icacls.exe $Path /remove:g ("*" + $broad) /q | Out-Null }
    $rights = if ($Container) { '(OI)(CI)F' } else { 'F' }
    foreach ($principal in @('S-1-5-18','S-1-5-32-544',$sid)) { & icacls.exe $Path /grant:r ("*" + $principal + ':' + $rights) /q | Out-Null }
    if ($LASTEXITCODE -ne 0) { throw "No se pudo preparar ACL de prueba: $Path" }
}
function Add-BroadRead([string] $Path, [bool] $Container) {
    $rights = if ($Container) { '(OI)(CI)RX' } else { 'RX' }
    & icacls.exe $Path /grant ("*S-1-5-32-545:" + $rights) /q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudo crear ACL amplia de prueba: $Path" }
}
function Write-Text([string] $Path, [string] $Text) { [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false))) }
function Hash([string] $Path) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Task-State { return [string](Get-ScheduledTask -TaskName $taskName -ErrorAction Stop).State }
function Copy-Tree([string] $Source, [string] $Destination) { Copy-Item -LiteralPath $Source -Destination $Destination -Recurse -Force }

try {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $backend = Join-Path $root 'python-apis'; $backups = Join-Path $root 'backups'; $aclParent = Join-Path $root 'acl-parent'
    $legacy = Join-Path $root 'python-apis.env'; $server = Join-Path $root 'server.py'; $openapi = Join-Path $root 'openapi.json'; $flag = Join-Path $root 'openapi-diff.flag'
    New-Item -ItemType Directory -Path $backend,$backups,$aclParent -Force | Out-Null
    Set-PrivateAcl $backend $true; Set-PrivateAcl $backups $true; Set-PrivateAcl $aclParent $true
    $envPath = Join-Path $backend '.env'; $envContent = "BASELINE_VALUE=unchanged`r`n"
    Write-Text $envPath $envContent; Write-Text $legacy "LEGACY_VALUE=unchanged`r`n"
    Set-PrivateAcl $envPath $false; Set-PrivateAcl $legacy $false
    foreach ($relative in @('.env.example','app\config.py','app\main.py','app\routers\voice.py','requirements.txt','tests\test_voice_ai_unit.py')) {
        $target = Join-Path $backend $relative; New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
        Write-Text $target ("baseline:$relative`r`n"); Set-PrivateAcl $target $false
    }
    Add-BroadRead $backend $true; Add-BroadRead $backups $true; Add-BroadRead $envPath $false; Add-BroadRead $legacy $false
    $openapiObject = [ordered]@{ openapi = '3.0.0'; info = [ordered]@{ title = 'IA0368 test'; version = '1' }; paths = [ordered]@{ '/health' = [ordered]@{ get = [ordered]@{} }; '/health/db' = [ordered]@{ get = [ordered]@{} } } }
    Write-Text $openapi (($openapiObject | ConvertTo-Json -Depth 10))
    $serverCode = @'
import http.server, json, os, sys
port=int(sys.argv[1]); openapi_path=sys.argv[2]; flag_path=sys.argv[3]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        if self.path in ('/health','/health/db'):
            body=b'{}'
        elif self.path == '/openapi.json':
            with open(openapi_path, encoding='utf-8') as f: data=json.load(f)
            if os.path.exists(flag_path): data['x-ia0368-diff']=True
            body=json.dumps(data, separators=(',',':')).encode()
        else: self.send_response(404); self.end_headers(); return
        self.send_response(200); self.send_header('Content-Type','application/json'); self.send_header('Content-Length',str(len(body))); self.end_headers(); self.wfile.write(body)
http.server.ThreadingHTTPServer(('127.0.0.1', port), H).serve_forever()
'@
    Write-Text $server $serverCode
    $port = 18768 + (Get-Random -Minimum 0 -Maximum 100)
    $actionArgs = "-u `"$server`" $port `"$openapi`" `"$flag`""
    $action = New-ScheduledTaskAction -Execute $python -Argument $actionArgs
    $principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Force | Out-Null; $taskCreated = $true
    Start-ScheduledTask -TaskName $taskName
    Start-Sleep -Seconds 2
    Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$port/health" -TimeoutSec 5 | Out-Null
    $health = "http://127.0.0.1:$port"

    $aclBackup = Join-Path $aclParent 'acl-before'
    $hard = Invoke-ChildScript $harden ([ordered]@{ BackendPath=$backend; EnvPath=$envPath; LegacyEnvPath=$legacy; BackupRoot=$backups; TaskName=$taskName; TaskSid=$sid; AclBackupPath=$aclBackup; Apply=$true })
    Assert ($hard.ExitCode -eq 0) "Endurecimiento integrado falló: $($hard.Output)"
    Write-Output 'CASE=harden; RESULT=PASS'
    foreach ($target in @($backend, $envPath, $backups)) {
        $rights = if ((Get-Item -LiteralPath $target).PSIsContainer) { '(OI)(CI)F' } else { 'F' }
        & icacls.exe $target /grant:r ("*" + $sid + ':' + $rights) /q | Out-Null
        Assert ($LASTEXITCODE -eq 0) "No se pudo conceder el acceso explícito al operador de prueba: $target"
    }
    $oldEnvHash = Hash $envPath

    $prep = Invoke-ChildScript $prepare ([ordered]@{ BackendPath=$backend; BackupRoot=$backups; PackagePath=$PackagePath; ManifestSha256=$ManifestSha256; TaskName=$taskName; PythonPath=$python; HealthBaseUrl=$health; LegacyEnvPath=$legacy })
    Assert ($prep.ExitCode -eq 0) "Respaldo integrado falló: $($prep.Output)"
    $backupPath = [regex]::Match($prep.Output, 'Respaldo completo y validado: (?<p>[^\r\n]+)').Groups['p'].Value.Trim()
    Assert (Test-Path -LiteralPath $backupPath -PathType Container) 'No se encontró el respaldo creado.'
    Write-Output 'CASE=prepare; RESULT=PASS'

    $missingFfprobe = Join-Path $root 'missing-ffprobe.exe'
    $fakeFfprobe = Join-Path $root 'ffprobe.exe'
    Copy-Item -LiteralPath (Get-Command cmd.exe).Source -Destination $fakeFfprobe -Force
    $confFail = Invoke-ChildScript $configure ([ordered]@{ EnvPath=$envPath; BackupRoot=$backups; PythonPath=$python; FfprobePath=$missingFfprobe; TestOnlyFakeKeys=$true })
    Expect-Failure $confFail 'configure-ffprobe-missing'; Assert ((Hash $envPath) -eq $oldEnvHash) 'configure modificó .env al fallar por FFprobe.'
    $env:IA0368_TEST_MODE = '1'
    $conf = Invoke-ChildScript $configure ([ordered]@{ EnvPath=$envPath; BackupRoot=$backups; PythonPath=$python; FfprobePath=$fakeFfprobe; TestOnlyFakeKeys=$true })
    Assert ($conf.ExitCode -eq 0) "Configuración integrada falló: $($conf.Output)"; Assert-NoSecret $conf.Output
    Write-Output 'CASE=configure-fake-keys; RESULT=PASS_NO_SECRET_OUTPUT'
    Write-Output ("EVIDENCE=prepare-env-backup; expected=" + ((Import-Csv (Join-Path $backupPath 'backup-manifest.csv') | Where-Object { $_.RelativePath -eq '.env' }).SHA256) + '; actual=' + (Hash (Join-Path $backupPath 'secrets\.env')))

    foreach ($relative in @('.env.example','app\config.py','app\main.py','app\routers\voice.py','app\voice_ai\__init__.py','app\voice_ai\audio.py','app\voice_ai\providers.py','app\voice_ai\rate_limit.py','app\voice_ai\schemas.py','app\voice_ai\service.py','requirements.txt','tests\test_voice_ai_unit.py')) {
        $source = Join-Path $PackagePath $relative; $target = Join-Path $backend $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null; Copy-Item -LiteralPath $source -Destination $target -Force
    }
    $thirdParty = Join-Path $backend 'app\voice_ai\audio.py'; Write-Text $thirdParty 'third-party modification`r`n'
    $badThird = Invoke-ChildScript $rollback ([ordered]@{ BackendPath=$backend; BackupPath=$backupPath; TaskName=$taskName; HealthBaseUrl=$health; PythonPath=$python; HealthAttempts=2; HealthDelaySec=1; AllowStopStart=$true })
    Expect-Failure $badThird 'rollback-third-party-new-file'; Assert ((Task-State) -eq 'Running') 'El rollback detuvo la tarea antes de validar el archivo nuevo.'
    Copy-Item -LiteralPath (Join-Path $PackagePath 'app\voice_ai\audio.py') -Destination $thirdParty -Force

    foreach ($case in @('backup-integrity','manifest-altered','dependency-diff')) {
        $bad = Join-Path $backups ('bad-' + $case); Copy-Tree $backupPath $bad
        if ($case -eq 'backup-integrity') { Write-Text (Join-Path $bad 'backend\app\config.py') 'tampered' }
        elseif ($case -eq 'manifest-altered') { Add-Content -LiteralPath (Join-Path $bad 'backup-manifest.csv') -Value 'tampered' }
        else { Add-Content -LiteralPath (Join-Path $bad 'pip-freeze.txt') -Value 'IA0368_FAKE_DEP==0.0.0' }
        $badResult = Invoke-ChildScript $rollback ([ordered]@{ BackendPath=$backend; BackupPath=$bad; TaskName=$taskName; HealthBaseUrl=$health; PythonPath=$python; HealthAttempts=2; HealthDelaySec=1; AllowStopStart=$true })
        Expect-Failure $badResult ('rollback-' + $case); Assert ((Task-State) -eq 'Running') "La tarea no permaneció activa en $case."
    }
    $success = Invoke-ChildScript $rollback ([ordered]@{ BackendPath=$backend; BackupPath=$backupPath; TaskName=$taskName; HealthBaseUrl=$health; PythonPath=$python; HealthAttempts=4; HealthDelaySec=1; AllowStopStart=$true; StartAfterRollback=$true; RestoreAcl=$true })
    Assert ($success.ExitCode -eq 0) "Rollback integrado falló: $($success.Output)"; Assert ($success.Output -match 'ROLLBACK_COMPLETADO=TRUE'); Assert ((Hash $envPath) -eq $oldEnvHash); Assert-NoSecret $success.Output
    Write-Output 'CASE=rollback-success-health-db-openapi-acl; RESULT=PASS'

    New-Item -ItemType File -Path $flag -Force | Out-Null
    $openapiFail = Invoke-ChildScript $rollback ([ordered]@{ BackendPath=$backend; BackupPath=$backupPath; TaskName=$taskName; HealthBaseUrl=$health; PythonPath=$python; HealthAttempts=2; HealthDelaySec=1; AllowStopStart=$true; StartAfterRollback=$true })
    Expect-Failure $openapiFail 'rollback-openapi-diff'; Write-Output ('EVIDENCE=openapi-failure; output=' + $openapiFail.Output); Assert ($openapiFail.Output -match 'RECOVERY_REQUIRED'); Remove-Item -LiteralPath $flag -Force
    $healthFail = Invoke-ChildScript $rollback ([ordered]@{ BackendPath=$backend; BackupPath=$backupPath; TaskName=$taskName; HealthBaseUrl='http://127.0.0.1:9'; PythonPath=$python; HealthAttempts=2; HealthDelaySec=1; AllowStopStart=$true; StartAfterRollback=$true })
    Expect-Failure $healthFail 'rollback-health-failure'; Assert ($healthFail.Output -match 'RECOVERY_REQUIRED')

    $partialRoot = Join-Path $root 'partial'; $partialBackend = Join-Path $partialRoot 'backend'; $partialBackups = Join-Path $partialRoot 'backups'; $partialParent = Join-Path $partialRoot 'acl-parent'; New-Item -ItemType Directory -Path $partialBackend,$partialBackups,$partialParent -Force | Out-Null
    Set-PrivateAcl $partialBackend $true; Set-PrivateAcl $partialBackups $true; Set-PrivateAcl $partialParent $true; Add-BroadRead $partialBackend $true; Add-BroadRead $partialBackups $true
    $partialEnv = Join-Path $partialBackend '.env'; Write-Text $partialEnv 'x=y`r`n'; Set-PrivateAcl $partialEnv $false; Add-BroadRead $partialEnv $false
    foreach ($failure in @('AfterInheritance','AfterFirstApply')) {
        $partialAcl = Join-Path $partialParent ('acl-' + $failure)
        $partial = Invoke-ChildScript $harden ([ordered]@{ BackendPath=$partialBackend; EnvPath=$partialEnv; LegacyEnvPath=(Join-Path $partialRoot 'legacy.env'); BackupRoot=$partialBackups; TaskName=$taskName; TaskSid=$sid; AclBackupPath=$partialAcl; SimulationFailure=$failure; Apply=$true })
        Expect-Failure $partial ('harden-' + $failure)
        $diag = Invoke-ChildScript $harden ([ordered]@{ BackendPath=$partialBackend; EnvPath=$partialEnv; LegacyEnvPath=(Join-Path $partialRoot 'legacy.env'); BackupRoot=$partialBackups; TaskName=$taskName; TaskSid=$sid; AclBackupPath=(Join-Path $partialParent ('diag-' + $failure)) })
        Assert ($diag.ExitCode -eq 0) "No se pudo verificar restauración ACL en $failure."; Assert ($diag.Output -match 'DIAGNOSTIC_ONLY')
    }
    Write-Output 'CASE=harden-partial-rollback; RESULT=PASS'
    Write-Output 'INTEGRATED_RESULT=PASS'
}
finally {
    if ($taskCreated) { Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
}
