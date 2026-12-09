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
function Get-BroadAllowRules([string] $Path) { $acl=Get-Acl -LiteralPath $Path; @($acl.Access|Where-Object{$_.AccessControlType -eq 'Allow' -and $script:BroadSids -contains (Get-SidValue $_.IdentityReference)}) }
function Assert-NotReparseChain([string] $Path, [string] $Label) {
    $cursor=[IO.Path]::GetFullPath($Path)
    while($cursor -and (Test-Path -LiteralPath $cursor)){ $item=Get-Item -LiteralPath $cursor -Force; if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint)-ne 0){throw "$Label contiene un punto de reanálisis: $cursor"};$parent=Split-Path -Parent $cursor;if($parent -eq $cursor){break};$cursor=$parent }
}
function Resolve-SafePythonPath([string] $Candidate) {
    if([string]::IsNullOrWhiteSpace($Candidate)){return $null};$trimmed=$Candidate.Trim().Trim('"')
    if($trimmed -match '(?i)\.(bat|cmd|ps1)$' -or (Split-Path -Leaf $trimmed) -notmatch '(?i)^python(?:\d+(?:\.\d+)*)?\.exe$' -or -not(Test-Path -LiteralPath $trimmed -PathType Leaf)){return $null}
    Assert-NotReparseChain $trimmed 'PythonPath';return(Resolve-Path -LiteralPath $trimmed).Path
}
function Test-PythonExecutable([string] $Path){$o=@(& $Path -c "import sys; print(sys.version_info[0])" 2>$null);return($LASTEXITCODE -eq 0 -and $o.Count -gt 0 -and [string]$o[0] -eq '3')}
function Normalize-Relative([string] $Path){$value=$Path.Replace('\','/');if($value.StartsWith('./')){$value=$value.Substring(2)};return $value}
function Get-SafeChildPath([string] $Root,[string]$Relative,[string]$Label){
    if([string]::IsNullOrWhiteSpace($Relative)-or[IO.Path]::IsPathRooted($Relative)-or$Relative.Contains(':')-or$Relative -match '(^|[\\/])\.\.([\\/]|$)'){throw "$Label contiene una ruta no relativa."}
    $rootFull=[IO.Path]::GetFullPath($Root).TrimEnd('\')+'\';$full=[IO.Path]::GetFullPath((Join-Path $Root ($Relative -replace '/','\')));if(-not$full.StartsWith($rootFull,[StringComparison]::OrdinalIgnoreCase)){throw "$Label sale de su raíz."};return $full
}
function Assert-SecureBackup([string] $Root){
    Assert-NotReparseChain $Root 'BackupPath';if((Get-BroadAllowRules $Root).Count -gt 0){throw 'El respaldo tiene Allow amplio.'}
    foreach($item in @(Get-ChildItem -LiteralPath $Root -Force -Recurse -ErrorAction Stop)){Assert-NotReparseChain $item.FullName 'Archivo del respaldo';if((Get-BroadAllowRules $item.FullName).Count -gt 0){throw "El respaldo contiene Allow amplio: $($item.Name)"}}
}
function Test-Hash([string]$Path,[string]$Expected,[string]$Label){if(-not(Test-Path -LiteralPath $Path -PathType Leaf)){throw "Falta $Label."};$actual=(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash;if($actual -ine $Expected){throw "SHA-256 no coincide para $Label."}}
function Test-BackupIntegrity([string]$Root){
    $file=Join-Path $Root 'backup-integrity.csv';if(-not(Test-Path -LiteralPath $file -PathType Leaf)){throw 'Falta backup-integrity.csv.'}
    foreach($row in @(Import-Csv -LiteralPath $file)){[void](Get-SafeChildPath $Root $row.RelativePath 'Integridad');$p=Join-Path $Root ($row.RelativePath -replace '/','\');Test-Hash $p $row.SHA256 $row.RelativePath;if(([IO.FileInfo]$p).Length -ne [int64]$row.Length){throw "Longitud no coincide: $($row.RelativePath)"}}
}
function Read-ValidatedManifest([string]$Root){
    $file=Join-Path $Root 'backup-manifest.csv';if(-not(Test-Path -LiteralPath $file -PathType Leaf)){throw 'Falta backup-manifest.csv.'};$rows=@(Import-Csv -LiteralPath $file);if($rows.Count -eq 0){throw 'backup-manifest.csv está vacío.'}
    if(@($rows|Group-Object RelativePath|Where-Object Count -gt 1).Count -gt 0){throw 'backup-manifest.csv contiene rutas duplicadas.'}
    foreach($row in $rows){$row.RelativePath=Normalize-Relative $row.RelativePath;if($row.RelativePath -ne '.env'){[void](Get-SafeChildPath $Root $row.RelativePath 'Manifest')};if($row.Status -notin @('BACKED_UP','ABSENT_PREDEPLOY')){throw 'Estado inválido en backup-manifest.csv'};if($row.Status -eq 'BACKED_UP' -and $row.SHA256 -notmatch '^[0-9A-Fa-f]{64}$'){throw "Hash inválido: $($row.RelativePath)"};if($row.Status -eq 'ABSENT_PREDEPLOY' -and $row.DeploySHA256 -notmatch '^[0-9A-Fa-f]{64}$'){throw "DeploySHA256 ausente: $($row.RelativePath)"}}
    if(@($rows|Where-Object RelativePath -eq '.env').Count -ne 1){throw 'El manifiesto debe contener exactamente una entrada .env.'};return $rows
}
function Test-DeploymentManifest([string]$Root,[object[]]$BackupRows){
    $file=Join-Path $Root 'deployment-manifest.csv';if(-not(Test-Path -LiteralPath $file -PathType Leaf)){throw 'Falta deployment-manifest.csv.'};$rows=@(Import-Csv -LiteralPath $file);if(@($rows|Group-Object RelativePath|Where-Object Count -gt 1).Count -gt 0){throw 'deployment-manifest.csv contiene duplicados.'}
    foreach($row in $rows){if($row.SHA256 -notmatch '^[0-9A-Fa-f]{64}$'){throw "Hash inválido en deployment-manifest.csv: $($row.RelativePath)"}}
    foreach($row in @($BackupRows|Where-Object RelativePath -ne '.env')){$pkg=$rows|Where-Object RelativePath -eq (Normalize-Relative $row.RelativePath)|Select-Object -First 1;if(-not$pkg -or $pkg.SHA256 -ine $row.DeploySHA256){throw "DeploySHA256 no coincide: $($row.RelativePath)"}}
}
function Restore-DaclFromSddl([string]$Path,[string]$Sddl){
    if(-not('IA0368.NativeAcl'-as[type])){Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace IA0368 { public static class NativeAcl { [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern uint SetNamedSecurityInfo(string name,int objectType,uint securityInfo,IntPtr owner,IntPtr group,IntPtr dacl,IntPtr sacl); } }
'@}
    $raw=New-Object Security.AccessControl.RawSecurityDescriptor($Sddl);if($null -eq $raw.DiscretionaryAcl){throw "DACL ausente: $Path"};$bytes=New-Object byte[] $raw.DiscretionaryAcl.BinaryLength;$raw.DiscretionaryAcl.GetBinaryForm($bytes,0);$ptr=[Runtime.InteropServices.Marshal]::AllocHGlobal($bytes.Length)
    try{[Runtime.InteropServices.Marshal]::Copy($bytes,0,$ptr,$bytes.Length);$flags=[uint32]4;if(($raw.ControlFlags-band[Security.AccessControl.ControlFlags]::DiscretionaryAclProtected)-ne 0){$flags=[uint32]($flags-bor[int64]2147483648)}else{$flags=[uint32]($flags-bor[int64]536870912)};$rc=[IA0368.NativeAcl]::SetNamedSecurityInfo($Path,1,$flags,[IntPtr]::Zero,[IntPtr]::Zero,$ptr,[IntPtr]::Zero);if($rc-ne 0){throw(New-Object ComponentModel.Win32Exception([int]$rc)).Message}}finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($ptr)}
}
function Get-AclRollbackRows([string]$Root){
    $file=Join-Path $Root 'acl-before-deployment.csv';if(-not(Test-Path -LiteralPath $file -PathType Leaf)){throw 'Falta acl-before-deployment.csv.'};$rows=@(Import-Csv -LiteralPath $file);$wanted=@($rows|Where-Object{[string]$_.RestoreOnRollback -ieq 'True'});if(@($wanted|Where-Object{[string]$_.Scope -ieq 'Backend'}).Count -eq 0 -or @($wanted|Where-Object{[string]$_.Scope -ieq 'Env'}).Count -eq 0){throw 'El inventario ACL no contiene Backend y Env restaurables.'};return $wanted
}
function Invoke-LocalGet([string]$Name,[string]$Url){try{$r=Invoke-WebRequest -UseBasicParsing -Uri $Url -Method Get -TimeoutSec 10;if($r.StatusCode-ne 200){throw "HTTP_$($r.StatusCode)"};return $r}catch{throw "Health falló ($Name): $($_.Exception.GetType().Name)"}}
function Wait-Health([string]$Name,[string]$Url){$last=$null;for($i=1;$i-le$HealthAttempts;$i++){try{Invoke-LocalGet $Name $Url|Out-Null;return}catch{$last=$_;if($i-lt$HealthAttempts){Start-Sleep -Seconds $HealthDelaySec}}};throw $last}
function Wait-TaskAndProcessStopped($Task,$Action){
    $execute=[string]$Action.Execute;$arguments=[string]$Action.Arguments
    for($i=1;$i-le$HealthAttempts;$i++){$state=[string](Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop).State;$procs=@(Get-CimInstance Win32_Process -ErrorAction Stop|Where-Object{([string]$_.ExecutablePath-ieq$execute)-and([string]::IsNullOrWhiteSpace($arguments)-or[string]$_.CommandLine -like "*$arguments*")});if($state-ne'Running'-and$procs.Count-eq 0){return};Start-Sleep -Seconds $HealthDelaySec}
    throw 'No se pudo verificar que la tarea y el proceso anterior terminaron.'
}
function Restore-Bytes([string]$Source,[string]$Target,[string]$ExpectedHash,[string]$TargetSddl){
    Test-Hash $Source $ExpectedHash ("fuente de rollback: " + $Source);Assert-NotReparseChain (Split-Path -Parent $Target) 'Destino de rollback';$parent=Split-Path -Parent $Target;New-Item -ItemType Directory -Path $parent -Force|Out-Null;$temp=Join-Path $parent('.rollback-'+[IO.Path]::GetRandomFileName());$replaceBackup=Join-Path $parent('.rollback-old-'+[IO.Path]::GetRandomFileName());New-Item -ItemType File -Path $temp -Force|Out-Null
    try{if($TargetSddl){Restore-DaclFromSddl $temp $TargetSddl}else{$acl=Get-Acl $temp;$acl.SetAccessRuleProtection($true,$false);foreach($rule in @($acl.Access)){[void]$acl.RemoveAccessRule($rule)};foreach($sid in @('S-1-5-18','S-1-5-32-544',(Get-SidValue([Security.Principal.WindowsIdentity]::GetCurrent().User)))){[void]$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)),'FullControl','None','None','Allow')))};Set-Acl $temp $acl};if((Get-BroadAllowRules $temp).Count-gt 0){throw 'Temporal de rollback no quedó protegido.'};[IO.File]::WriteAllBytes($temp,[IO.File]::ReadAllBytes($Source));if(Test-Path -LiteralPath $Target -PathType Leaf){[IO.File]::Replace($temp,$Target,$replaceBackup,$true);$temp=$null}else{Move-Item -LiteralPath $temp -Destination $Target -Force;$temp=$null};Test-Hash $Target $ExpectedHash $Target;if(Test-Path -LiteralPath $replaceBackup -PathType Leaf){Remove-Item -LiteralPath $replaceBackup -Force -ErrorAction Stop;$replaceBackup=$null}}finally{if($temp-and(Test-Path -LiteralPath $temp)){Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue};if($replaceBackup-and(Test-Path -LiteralPath $replaceBackup)){Remove-Item -LiteralPath $replaceBackup -Force -ErrorAction SilentlyContinue}}
}
function Compare-OpenApi([string]$BeforePath){$before=Get-Content -LiteralPath $BeforePath -Raw|ConvertFrom-Json;$r=Invoke-WebRequest -UseBasicParsing -Uri($HealthBaseUrl.TrimEnd('/')+'/openapi.json') -Method Get -TimeoutSec 10;if($r.StatusCode-ne 200){throw 'OpenAPI no respondió HTTP 200'};$after=$r.Content|ConvertFrom-Json;$b=($before|ConvertTo-Json -Depth 100 -Compress);$a=($after|ConvertTo-Json -Depth 100 -Compress);if($a-ne$b){throw 'Contrato OpenAPI completo diferente después del rollback.'};return [pscustomobject]@{Check='OpenAPI';Status='MATCH';Detail='Contrato completo coincidente'} }
function Test-PipFreeze([string]$Path,[string]$Python){$expected=@(Get-Content -LiteralPath $Path|Where-Object{-not[String]::IsNullOrWhiteSpace($_)}|Sort-Object);$actual=@(& $Python -m pip freeze 2>$null|Where-Object{-not[String]::IsNullOrWhiteSpace($_)}|Sort-Object);if($LASTEXITCODE-ne 0-or(@($expected)-join"`n")-ne(@($actual)-join"`n")){throw 'Dependencias instaladas diferentes de pip-freeze.txt.'}}

$resolvedBackend = (Resolve-Path -LiteralPath $BackendPath).Path
$resolvedBackup = (Resolve-Path -LiteralPath $BackupPath).Path
Assert-SecureBackup $resolvedBackup
Test-BackupIntegrity $resolvedBackup
foreach ($required in @('backup-manifest.csv','deployment-manifest.csv','FastAPI_IoT.task.xml','openapi.before.json','pip-freeze.txt','secrets\.env')) {
    if (-not (Test-Path -LiteralPath (Join-Path $resolvedBackup $required) -PathType Leaf)) { throw "Falta $required." }
}
$manifest = @(Read-ValidatedManifest $resolvedBackup)
Test-DeploymentManifest $resolvedBackup $manifest
$aclRows = @(Get-AclRollbackRows $resolvedBackup)
foreach ($row in $manifest) {
    $isEnv = [string]$row.RelativePath -ieq '.env'
    $target = if ($isEnv) { Join-Path $resolvedBackend '.env' } else { Get-SafeChildPath $resolvedBackend $row.RelativePath 'Destino' }
    Assert-NotReparseChain (Split-Path -Parent $target) 'Destino'
    if ([string]$row.Status -ieq 'BACKED_UP') {
        $source = if ($isEnv) { Join-Path $resolvedBackup 'secrets\.env' } else { Get-SafeChildPath (Join-Path $resolvedBackup 'backend') $row.RelativePath 'Fuente' }
        Test-Hash $source $row.SHA256 $row.RelativePath
    } elseif (Test-Path -LiteralPath $target -PathType Leaf) {
        $current = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
        if ($current -ine $row.DeploySHA256) { throw "Archivo nuevo modificado por tercero: $($row.RelativePath)" }
    }
}
$resolvedPython = Resolve-SafePythonPath $PythonPath
if ($PythonPath -and -not $resolvedPython) { throw 'PythonPath inválido.' }
if (-not $resolvedPython) { $resolvedPython = Resolve-SafePythonPath ((Get-Command python.exe -ErrorAction Stop).Source) }
if (-not $resolvedPython -or -not (Test-PythonExecutable $resolvedPython)) { throw 'Python no verificable.' }
Test-PipFreeze (Join-Path $resolvedBackup 'pip-freeze.txt') $resolvedPython
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
$action = @($task.Actions | Select-Object -First 1)[0]
$wasRunning = [string]$task.State -ieq 'Running'
if ($wasRunning -and -not $AllowStopStart) { throw 'La tarea está activa; se requiere -AllowStopStart.' }
if ($StartAfterRollback -and -not $AllowStopStart) { throw 'StartAfterRollback requiere -AllowStopStart.' }
if (-not $PSCmdlet.ShouldProcess($resolvedBackend, 'Restaurar archivos verificados sin registrar nuevamente la tarea')) { return }
$stopped = $false; $started = $false; $serviceVerified = $false; $completed = @()
try {
    if ($wasRunning) { Stop-ScheduledTask -TaskName $TaskName -ErrorAction Stop; $stopped = $true; Wait-TaskAndProcessStopped $task $action }
    foreach ($row in @($manifest | Where-Object { [string]$_.RelativePath -ine '.env' })) {
        $target = Get-SafeChildPath $resolvedBackend $row.RelativePath 'Destino'
        if ([string]$row.Status -ieq 'BACKED_UP') {
            $source = Get-SafeChildPath (Join-Path $resolvedBackup 'backend') $row.RelativePath 'Fuente'
            Restore-Bytes $source $target $row.SHA256 ''
            $completed += $row.RelativePath
        } elseif (Test-Path -LiteralPath $target) {
            Remove-Item -LiteralPath $target -Force
            $completed += $row.RelativePath
        }
    }
    $envRow = @($manifest | Where-Object { [string]$_.RelativePath -ieq '.env' })[0]
    if ($null -eq $envRow) { throw 'Falta la entrada .env en backup-manifest.csv.' }
    $envAcl = (@($aclRows | Where-Object { [string]$_.Scope -ieq 'Env' }) | Select-Object -First 1).SDDL
    Restore-Bytes (Join-Path $resolvedBackup 'secrets\.env') (Join-Path $resolvedBackend '.env') $envRow.SHA256 $envAcl
    $completed += '.env'
    if ($RestoreAcl) {
        foreach ($row in $aclRows) {
            if (-not (Test-Path -LiteralPath $row.Path)) { throw "Falta destino ACL: $($row.Path)" }
            Restore-DaclFromSddl $row.Path $row.SDDL
            if ((Get-Acl $row.Path).Sddl -ne $row.SDDL) { throw "SDDL no coincide: $($row.Path)" }
        }
        Write-Output 'ACL restauradas y verificadas desde acl-before-deployment.csv.'
    } else { Write-Output 'ACL no restauradas; use -RestoreAcl con autorización explícita.' }
    if ($StartAfterRollback) {
        Start-ScheduledTask -TaskName $TaskName -ErrorAction Stop; $started = $true
        Wait-Health '/health' ($HealthBaseUrl.TrimEnd('/') + '/health')
        Wait-Health '/health/db' ($HealthBaseUrl.TrimEnd('/') + '/health/db')
        Compare-OpenApi (Join-Path $resolvedBackup 'openapi.before.json') | Out-Host
        $serviceVerified = $true
    } else { Write-Output 'ARCHIVOS_RESTAURADOS_SERVICIO_NO_INICIADO=TRUE' }
    if ($serviceVerified) { Write-Output "ROLLBACK_COMPLETADO=TRUE; entradas=$($completed.Count)" } else { Write-Output 'ROLLBACK_COMPLETADO=FALSE; motivo=servicio_no_iniciado' }
} catch {
    if ($started) { Write-Output 'RECOVERY_REQUIRED=El servicio fue iniciado pero health/OpenAPI no quedaron verificados.' }
    elseif ($stopped) { Write-Output 'RECOVERY_REQUIRED=FastAPI_IoT quedó detenido; rollback incompleto.' }
    Write-Error $_ -ErrorAction Continue
    throw
}
