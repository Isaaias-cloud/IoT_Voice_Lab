#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [string] $EnvPath = 'C:\python-apis\.env',
    [string] $BackupRoot = 'C:\backups',
    [string] $PythonPath = '',
    [string] $FfprobePath = 'C:\tools\ffprobe\ffprobe.exe',
    [ValidateSet('None', 'BeforeReplace', 'AfterReplaceBeforeVerify', 'AfterVerify')]
    [string] $SimulationFailure = 'None',
    [switch] $TestOnlyFakeKeys
)

$ErrorActionPreference = 'Stop'
$script:ModificationStarted = $false
$script:TempPath = $null
$script:BackupPath = $null
$script:BroadSids = @('S-1-1-0', 'S-1-5-11', 'S-1-5-32-545', 'S-1-5-32-546', 'S-1-5-7')
$script:VoiceKeys = @('GEMINI_API_KEY','GEMINI_MODEL','GROQ_API_KEY','GROQ_TRANSCRIPTION_MODEL','GROQ_CHAT_MODEL','VOICE_FFPROBE_PATH')

function Get-SidValue($IdentityReference) { try { return $IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { return 'SID_UNRESOLVED' } }
function Get-BroadAllowRules([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    @($acl.Access | Where-Object { $_.AccessControlType -eq 'Allow' -and $script:BroadSids -contains (Get-SidValue $_.IdentityReference) })
}
function Assert-NoBroadAllow([string] $Path, [string] $Label) { if ((Get-BroadAllowRules $Path).Count -gt 0) { throw "$Label tiene permisos Allow amplios; se aborta sin modificar .env." } }
function Assert-NotReparse([string] $Path, [string] $Label) { $item = Get-Item -LiteralPath $Path -Force; if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "$Label es un punto de reanálisis." } }
function Assert-NotReparseChain([string] $Path, [string] $Label) {
    $cursor = [IO.Path]::GetFullPath($Path)
    while ($cursor -and (Test-Path -LiteralPath $cursor)) { Assert-NotReparse $cursor $Label; $parent = Split-Path -Parent $cursor; if ($parent -eq $cursor) { break }; $cursor = $parent }
}
function Resolve-SafePythonPath([string] $Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $null }
    $trimmed = $Candidate.Trim().Trim('"')
    if ($trimmed -match '(?i)\.(bat|cmd|ps1)$' -or (Split-Path -Leaf $trimmed) -notmatch '(?i)^python(?:\d+(?:\.\d+)*)?\.exe$' -or -not (Test-Path -LiteralPath $trimmed -PathType Leaf)) { return $null }
    Assert-NotReparseChain $trimmed 'PythonPath'
    return (Resolve-Path -LiteralPath $trimmed).Path
}
function Test-PythonExecutable([string] $Path) { $o=@(& $Path -c "import sys; print(sys.version_info[0])" 2>$null); return ($LASTEXITCODE -eq 0 -and $o.Count -gt 0 -and [string]$o[0] -eq '3') }
function Test-FfprobeExecutable([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "FFprobe no existe: $Path" }
    Assert-NotReparseChain $Path 'FFprobePath'
    & $Path -version 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "FFprobe no pudo ejecutarse: $Path" }
}
function Test-DotEnvParser([string] $Path, [string] $Python, [string] $ExpectedFfprobePath) {
    $code = "import sys; from dotenv import dotenv_values; d=dotenv_values(sys.argv[1]); req=['GEMINI_API_KEY','GEMINI_MODEL','GROQ_API_KEY','GROQ_TRANSCRIPTION_MODEL','GROQ_CHAT_MODEL','VOICE_FFPROBE_PATH']; ok=all(isinstance(d.get(k),str) and d.get(k).strip() for k in req) and d.get('VOICE_FFPROBE_PATH') == sys.argv[2]; raise SystemExit(0 if ok else 2)"
    & $Python -c $code $Path $ExpectedFfprobePath 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'La interpretación real de .env mediante python-dotenv falló.' }
}
function Set-SddlExact([string] $Path, [string] $Sddl) {
    if (-not ('IA0368.ConfigureNativeAcl' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace IA0368 { public static class ConfigureNativeAcl {
    [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern uint SetNamedSecurityInfo(string name, int objectType, uint securityInfo, IntPtr owner, IntPtr group, IntPtr dacl, IntPtr sacl);
} }
'@
    }
    $raw = New-Object Security.AccessControl.RawSecurityDescriptor($Sddl)
    $ownerBytes = New-Object byte[] $raw.Owner.BinaryLength; $raw.Owner.GetBinaryForm($ownerBytes, 0)
    $groupBytes = New-Object byte[] $raw.Group.BinaryLength; $raw.Group.GetBinaryForm($groupBytes, 0)
    $daclBytes = New-Object byte[] $raw.DiscretionaryAcl.BinaryLength; $raw.DiscretionaryAcl.GetBinaryForm($daclBytes, 0)
    $ownerPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal($ownerBytes.Length); $groupPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal($groupBytes.Length); $daclPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal($daclBytes.Length)
    try {
        [Runtime.InteropServices.Marshal]::Copy($ownerBytes, 0, $ownerPtr, $ownerBytes.Length); [Runtime.InteropServices.Marshal]::Copy($groupBytes, 0, $groupPtr, $groupBytes.Length); [Runtime.InteropServices.Marshal]::Copy($daclBytes, 0, $daclPtr, $daclBytes.Length)
        $flags = [uint32](1 + 2 + 4); if (($raw.ControlFlags -band [Security.AccessControl.ControlFlags]::DiscretionaryAclProtected) -ne 0) { $flags = [uint32]($flags -bor [int64]2147483648) } else { $flags = [uint32]($flags -bor [int64]536870912) }
        $code = [IA0368.ConfigureNativeAcl]::SetNamedSecurityInfo($Path, 1, $flags, $ownerPtr, $groupPtr, $daclPtr, [IntPtr]::Zero)
        if ($code -ne 0) { throw (New-Object ComponentModel.Win32Exception([int]$code)).Message }
    } finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($ownerPtr); [Runtime.InteropServices.Marshal]::FreeHGlobal($groupPtr); [Runtime.InteropServices.Marshal]::FreeHGlobal($daclPtr) }
}
function Set-PrivateDirectoryAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path; $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($sid in @('S-1-5-18','S-1-5-32-544',(Get-SidValue ([Security.Principal.WindowsIdentity]::GetCurrent().User)))) {
        [void]$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl; Assert-NoBroadAllow $Path 'El respaldo'
}
function Set-PrivateFileAcl([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path; $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
    foreach ($sid in @('S-1-5-18','S-1-5-32-544',(Get-SidValue ([Security.Principal.WindowsIdentity]::GetCurrent().User)))) {
        [void]$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'None', 'None', 'Allow')))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl; Assert-NoBroadAllow $Path 'El archivo generado'
}
function Read-SecretText([string] $Prompt) {
    $secure = Read-Host -Prompt $Prompt -AsSecureString; $ptr = [IntPtr]::Zero
    try { $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure); return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { if ($ptr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }; $secure.Dispose() }
}
function Get-TextInfo([byte[]] $Bytes) {
    if ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) { return @{ Encoding = New-Object Text.UTF8Encoding($false); Preamble = [byte[]](0xEF,0xBB,0xBF); Length = 3 } }
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) { return @{ Encoding = New-Object Text.UnicodeEncoding($false,$false); Preamble = [byte[]](0xFF,0xFE); Length = 2 } }
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF) { return @{ Encoding = New-Object Text.UnicodeEncoding($true,$false); Preamble = [byte[]](0xFE,0xFF); Length = 2 } }
    return @{ Encoding = New-Object Text.UTF8Encoding($false); Preamble = [byte[]]@(); Length = 0 }
}
function Get-TextContent([byte[]] $Bytes, $Info) { return $Info.Encoding.GetString($Bytes, $Info.Length, $Bytes.Length - $Info.Length) }
function Get-TextBytes([string] $Content, $Info) {
    $body = $Info.Encoding.GetBytes($Content); $result = New-Object byte[] ($Info.Preamble.Length + $body.Length)
    [Array]::Copy($Info.Preamble, 0, $result, 0, $Info.Preamble.Length); [Array]::Copy($body, 0, $result, $Info.Preamble.Length, $body.Length); return $result
}
function Get-EnvAssignments([string] $Content) {
    $map = @{}
    foreach ($m in [regex]::Matches($Content, '(?m)^[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*=[ \t]*([^\r\n]*)')) { $map[$m.Groups[1].Value] = $m.Groups[2].Value }
    return $map
}
function Assert-NoDuplicateEnvKeys([string] $Content) {
    $keys = @([regex]::Matches($Content, '(?m)^[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*=') | ForEach-Object { $_.Groups[1].Value })
    if (@($keys | Group-Object | Where-Object Count -gt 1).Count -gt 0) { throw 'El .env contiene variables duplicadas; se aborta sin modificarlo.' }
}
function Assert-SafeValue([string] $Key, [string] $Value) { if ($null -eq $Value -or $Value -match '[\r\n\0]') { throw "Valor inválido para $Key; no se aceptan saltos de línea ni NUL." } }
function Upsert-EnvLine([string] $Content, [string] $Key, [string] $Value) {
    Assert-SafeValue $Key $Value
    $pattern = '(?m)^(?<prefix>[ \t]*' + [regex]::Escape($Key) + '[ \t]*=[ \t]*)[^\r\n]*'
    $matches = [regex]::Matches($Content, $pattern)
    if ($matches.Count -gt 1) { throw "La variable $Key está duplicada; se aborta sin modificar .env." }
    if ($matches.Count -eq 1) { return [regex]::Replace($Content, $pattern, { param($m) $m.Groups['prefix'].Value + $Value }, 1) }
    $crlf = [char]13 + [char]10; $lineEnding = if ($Content.Contains($crlf)) { $crlf } elseif ($Content.Contains([char]10)) { [char]10 } else { $crlf }
    $separator = if ($Content.Length -eq 0 -or $Content.EndsWith($lineEnding)) { '' } else { $lineEnding }
    return $Content + $separator + $Key + '=' + $Value + $lineEnding
}
function Assert-Candidate([string] $Original, [string] $Candidate) {
    Assert-NoDuplicateEnvKeys $Candidate
    foreach ($key in $script:VoiceKeys) {
        $found = @([regex]::Matches($Candidate, '(?m)^[ \t]*' + [regex]::Escape($key) + '[ \t]*=[ \t]*(?<value>[^\r\n]*)') | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Groups['value'].Value) })
        if ($found.Count -ne 1) { throw "Verificación de candidato fallida para $key." }
    }
    $originalMap = Get-EnvAssignments $Original; $candidateMap = Get-EnvAssignments $Candidate
    foreach ($key in $originalMap.Keys) {
        if (-not $candidateMap.ContainsKey($key)) { throw 'El candidato no conserva todas las variables existentes.' }
        if ($script:VoiceKeys -notcontains $key -and $originalMap[$key] -cne $candidateMap[$key]) { throw "El valor no relacionado de $key cambió." }
    }
}
function Get-BytesHash([byte[]] $Bytes) { $sha = [Security.Cryptography.SHA256]::Create(); try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant() } finally { $sha.Dispose() } }
function Write-ProtectedBytes([string] $Path, [byte[]] $Bytes, [string] $Sddl) { [IO.File]::WriteAllBytes($Path, [byte[]]@()); Set-SddlExact $Path $Sddl; [IO.File]::WriteAllBytes($Path, $Bytes); Assert-NoBroadAllow $Path 'Archivo temporal' }
function New-SafeTempFile([string] $Directory, [byte[]] $Bytes, [string] $Sddl) { $path = Join-Path $Directory ([IO.Path]::GetRandomFileName()); Write-ProtectedBytes $path $Bytes $Sddl; return $path }
function Assert-ExactState([string] $Path, [byte[]] $ExpectedBytes, [string] $ExpectedSddl) { if ((Get-BytesHash ([IO.File]::ReadAllBytes($Path))) -ne (Get-BytesHash $ExpectedBytes)) { throw 'La verificación SHA-256 del .env falló.' }; if ((Get-Acl -LiteralPath $Path).Sddl -ne $ExpectedSddl) { throw 'La verificación SDDL del .env falló.' } }
function Restore-Original([string] $Path, [string] $Directory, [string] $BackupDirectory, [byte[]] $Bytes, [string] $Sddl) {
    $restoreTemp = New-SafeTempFile $Directory $Bytes $Sddl; $replaceBackup = Join-Path $BackupDirectory ('restore-current-' + [IO.Path]::GetRandomFileName())
    try { [IO.File]::Replace($restoreTemp, $Path, $replaceBackup, $true); $restoreTemp = $null; Set-SddlExact $Path $Sddl; Assert-ExactState $Path $Bytes $Sddl; Assert-NoBroadAllow $replaceBackup 'Respaldo de restauración' }
    finally { if ($restoreTemp -and (Test-Path -LiteralPath $restoreTemp)) { Remove-Item -LiteralPath $restoreTemp -Force -ErrorAction SilentlyContinue } }
}
function Invoke-SimulatedFailure([string] $Point) { if ($SimulationFailure -eq $Point -and ($env:IA0368_TEST_MODE -eq '1' -or $env:IA0367_TEST_MODE -eq '1' -or $env:IA0365_TEST_MODE -eq '1')) { throw "Fallo simulado en punto controlado: $Point" } }

if (-not (Test-Path -LiteralPath $EnvPath -PathType Leaf)) { throw "No existe .env: $EnvPath" }
if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) { throw "No existe BackupRoot: $BackupRoot" }
if ($TestOnlyFakeKeys -and $env:IA0365_TEST_MODE -ne '1' -and $env:IA0368_TEST_MODE -ne '1') { throw 'TestOnlyFakeKeys requiere modo de prueba explícito.' }
Assert-NotReparseChain $EnvPath 'EnvPath'; Assert-NotReparseChain $BackupRoot 'BackupRoot'; Assert-NoBroadAllow $EnvPath '.env'; Assert-NoBroadAllow $BackupRoot 'BackupRoot'
$resolvedPython = if ([string]::IsNullOrWhiteSpace($PythonPath)) { $cmd=(Get-Command python.exe -ErrorAction Stop).Source; Resolve-SafePythonPath $cmd } else { Resolve-SafePythonPath $PythonPath }
if (-not $resolvedPython -or -not (Test-PythonExecutable $resolvedPython)) { throw 'NO_VERIFICABLE: Python no está disponible para verificar python-dotenv.' }
Test-FfprobeExecutable $FfprobePath
$originalBytes = [IO.File]::ReadAllBytes($EnvPath); $originalSddl = (Get-Acl -LiteralPath $EnvPath).Sddl; $info = Get-TextInfo $originalBytes; $originalContent = Get-TextContent $originalBytes $info; Assert-NoDuplicateEnvKeys $originalContent
if (-not $PSCmdlet.ShouldProcess($EnvPath, 'Actualizar variables IA con respaldo protegido y reemplazo transaccional')) { return }
try {
    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'; $script:BackupPath = Join-Path $BackupRoot ('voice_keys_' + $timestamp)
    if (Test-Path -LiteralPath $script:BackupPath) { throw "El respaldo ya existe: $script:BackupPath" }
    New-Item -ItemType Directory -Path $script:BackupPath -Force | Out-Null; Set-PrivateDirectoryAcl $script:BackupPath
    $backupEnv = Join-Path $script:BackupPath '.env.original'; New-Item -ItemType File -Path $backupEnv -Force | Out-Null; Set-PrivateFileAcl $backupEnv; [IO.File]::WriteAllBytes($backupEnv, $originalBytes); Assert-ExactState $backupEnv $originalBytes (Get-Acl -LiteralPath $backupEnv).Sddl
    [IO.File]::WriteAllText((Join-Path $script:BackupPath 'original.sha256'), (Get-BytesHash $originalBytes), (New-Object Text.UTF8Encoding($false))); [IO.File]::WriteAllText((Join-Path $script:BackupPath 'original.sddl'), $originalSddl, (New-Object Text.UTF8Encoding($false)))
    $gemini = if ($TestOnlyFakeKeys) { 'IA0365_TEST_GEMINI_KEY' } else { Read-SecretText 'GEMINI_API_KEY (entrada oculta)' }; $groq = if ($TestOnlyFakeKeys) { 'IA0365_TEST_GROQ_KEY' } else { Read-SecretText 'GROQ_API_KEY (entrada oculta)' }
    Assert-SafeValue 'GEMINI_API_KEY' $gemini; Assert-SafeValue 'GROQ_API_KEY' $groq
    $candidate = $originalContent; $candidate = Upsert-EnvLine $candidate 'GEMINI_API_KEY' $gemini; $candidate = Upsert-EnvLine $candidate 'GEMINI_MODEL' 'gemini-2.5-flash'; $candidate = Upsert-EnvLine $candidate 'GROQ_API_KEY' $groq; $candidate = Upsert-EnvLine $candidate 'GROQ_TRANSCRIPTION_MODEL' 'whisper-large-v3-turbo'; $candidate = Upsert-EnvLine $candidate 'GROQ_CHAT_MODEL' 'openai/gpt-oss-20b'; $candidate = Upsert-EnvLine $candidate 'VOICE_FFPROBE_PATH' $FfprobePath
    Assert-Candidate $originalContent $candidate; $candidateBytes = Get-TextBytes $candidate $info; $candidateHash = Get-BytesHash $candidateBytes
    $script:TempPath = New-SafeTempFile (Split-Path -Parent $EnvPath) $candidateBytes $originalSddl; Test-DotEnvParser $script:TempPath $resolvedPython $FfprobePath; Invoke-SimulatedFailure 'BeforeReplace'; $script:ModificationStarted = $true
    $replaceBackup = Join-Path $script:BackupPath 'replace-original.env'; [IO.File]::Replace($script:TempPath, $EnvPath, $replaceBackup, $true); $script:TempPath = $null; Set-SddlExact $EnvPath $originalSddl; Assert-NoBroadAllow $replaceBackup 'replace-original.env'; Invoke-SimulatedFailure 'AfterReplaceBeforeVerify'
    $actualBytes = [IO.File]::ReadAllBytes($EnvPath); if ((Get-BytesHash $actualBytes) -ne $candidateHash) { throw 'La SHA-256 posterior al reemplazo no coincide con el candidato.' }; $actualContent = Get-TextContent $actualBytes $info; Assert-Candidate $originalContent $actualContent; Assert-ExactState $EnvPath $candidateBytes $originalSddl; Invoke-SimulatedFailure 'AfterVerify'
    Write-Output "Variables IA actualizadas con respaldo protegido: $script:BackupPath"; Write-Output 'No se mostraron valores, no se reinició FastAPI_IoT y la ACL original se conservó.'
} catch {
    $failure = $_
    if ($script:ModificationStarted) { try { Restore-Original $EnvPath (Split-Path -Parent $EnvPath) $script:BackupPath $originalBytes $originalSddl; Write-Output 'La modificación fallida fue revertida; SHA-256 y SDDL originales verificados.' } catch { throw "Fallo crítico: no se pudo restaurar .env exactamente. Original=$($failure.Exception.Message); Restauración=$($_.Exception.Message)" } }
    throw
} finally {
    if ($script:TempPath -and (Test-Path -LiteralPath $script:TempPath)) { Remove-Item -LiteralPath $script:TempPath -Force -ErrorAction SilentlyContinue }
    $gemini = $null; $groq = $null; $candidate = $null; $originalContent = $null; $originalBytes = $null
}
