#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [string] $EnvPath = 'C:\python-apis\.env',
    [string] $BackupRoot = 'C:\backups',
    [ValidateSet('None', 'BeforeReplace', 'AfterReplaceBeforeVerify', 'AfterVerify')]
    [string] $SimulationFailure = 'None',
    [switch] $TestOnlyFakeKeys
)

$ErrorActionPreference = 'Stop'
$script:ModificationStarted = $false
$script:TempPath = $null
$script:BackupPath = $null

function Get-SidValue($IdentityReference) {
    try { return $IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value }
    catch { return 'SID_UNRESOLVED' }
}

function Get-BroadAllowRules([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    $broadSids = @('S-1-1-0', 'S-1-5-11', 'S-1-5-32-545', 'S-1-5-32-546', 'S-1-5-7')
    @($acl.Access | Where-Object {
        $_.AccessControlType -eq 'Allow' -and $broadSids -contains (Get-SidValue $_.IdentityReference)
    })
}

function Assert-NoBroadAllow([string] $Path, [string] $Label) {
    if ((Get-BroadAllowRules $Path).Count -gt 0) {
        throw "$Label tiene permisos Allow para un principal amplio; se aborta sin modificar .env."
    }
}

function Set-SddlExact([string] $Path, [string] $Sddl) {
    $security = New-Object Security.AccessControl.FileSecurity
    $security.SetSecurityDescriptorSddlForm($Sddl)
    Set-Acl -LiteralPath $Path -AclObject $security
}

function Set-PrivateDirectoryAcl([string] $Path) {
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
    if ((Get-BroadAllowRules $Path).Count -gt 0) { throw "El respaldo no quedó protegido: $Path" }
}

function Read-SecretText([string] $Prompt) {
    $secure = Read-Host -Prompt $Prompt -AsSecureString
    $ptr = [IntPtr]::Zero
    try {
        $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
    } finally {
        if ($ptr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
        $secure.Dispose()
    }
}

function Get-TextEncoding([byte[]] $Bytes) {
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) { return New-Object Text.UnicodeEncoding($false, $true) }
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF) { return New-Object Text.UnicodeEncoding($true, $true) }
    if ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) { return New-Object Text.UTF8Encoding($true) }
    return New-Object Text.UTF8Encoding($false)
}

function Get-EnvKeys([string] $Content) {
    $keys = @()
    foreach ($match in [regex]::Matches($Content, '(?m)^[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*=')) {
        $keys += $match.Groups[1].Value
    }
    return $keys
}

function Assert-NoDuplicateEnvKeys([string] $Content) {
    $duplicates = @(Get-EnvKeys $Content | Group-Object | Where-Object Count -gt 1)
    if ($duplicates.Count -gt 0) { throw 'El .env contiene variables duplicadas; se aborta sin modificarlo.' }
}

function Upsert-EnvLine([string] $Content, [string] $Key, [string] $Value) {
    $pattern = '(?m)^(?<prefix>[ \t]*' + [regex]::Escape($Key) + '[ \t]*=[ \t]*).*$'
    $matches = [regex]::Matches($Content, $pattern)
    if ($matches.Count -gt 1) { throw "La variable $Key está duplicada; se aborta sin modificar .env." }
    if ($matches.Count -eq 1) {
        return [regex]::Replace($Content, $pattern, { param($match) $match.Groups['prefix'].Value + $Value }, 1)
    }
    $crlf = [char]13 + [char]10
    $lineEnding = if ($Content.Contains($crlf)) { $crlf } else { [char]10 }
    $prefix = if ($Content.Length -eq 0 -or $Content.EndsWith($lineEnding)) { '' } else { $lineEnding }
    return $Content + $prefix + $Key + '=' + $Value + $lineEnding
}

function Assert-Candidate([string] $Original, [string] $Candidate) {
    Assert-NoDuplicateEnvKeys $Candidate
    foreach ($key in @('GEMINI_API_KEY', 'GEMINI_MODEL', 'GROQ_API_KEY', 'GROQ_TRANSCRIPTION_MODEL', 'GROQ_CHAT_MODEL')) {
        $found = @([regex]::Matches($Candidate, '(?m)^[ \t]*' + [regex]::Escape($key) + '[ \t]*(?:=)[ \t]*(?<value>[^\r\n]*)') | Where-Object {
            -not [string]::IsNullOrWhiteSpace($_.Groups['value'].Value)
        })
        if ($found.Count -ne 1) { throw "Verificación de candidato fallida para $key." }
    }
    $originalKeys = @(Get-EnvKeys $Original | Sort-Object -Unique)
    $candidateKeys = @(Get-EnvKeys $Candidate | Sort-Object -Unique)
    foreach ($key in $originalKeys) {
        if ($candidateKeys -notcontains $key) { throw 'El candidato no conserva todas las variables existentes.' }
    }
}

function Write-ProtectedBytes([string] $Path, [byte[]] $Bytes, [string] $Sddl) {
    [IO.File]::WriteAllBytes($Path, [byte[]]@())
    Set-SddlExact $Path $Sddl
    [IO.File]::WriteAllBytes($Path, $Bytes)
}

function New-SafeTempFile([string] $Directory, [byte[]] $Bytes, [string] $Sddl) {
    $path = Join-Path $Directory ([IO.Path]::GetRandomFileName())
    Write-ProtectedBytes $path $Bytes $Sddl
    return $path
}

function Get-BytesHash([byte[]] $Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Assert-ExactState([string] $Path, [byte[]] $ExpectedBytes, [string] $ExpectedSddl) {
    $actualBytes = [IO.File]::ReadAllBytes($Path)
    $actualSddl = (Get-Acl -LiteralPath $Path).Sddl
    if ((Get-BytesHash $actualBytes) -ne (Get-BytesHash $ExpectedBytes)) { throw 'La verificación SHA-256 del .env falló.' }
    if ($actualSddl -ne $ExpectedSddl) { throw 'La verificación SDDL del .env falló.' }
}

function Restore-Original([string] $Path, [string] $Directory, [string] $BackupDirectory, [byte[]] $Bytes, [string] $Sddl) {
    $restoreTemp = New-SafeTempFile $Directory $Bytes $Sddl
    $replaceBackup = Join-Path $BackupDirectory ('restore-current-' + [IO.Path]::GetRandomFileName())
    try {
        [IO.File]::Replace($restoreTemp, $Path, $replaceBackup, $true)
        $restoreTemp = $null
        Set-SddlExact $Path $Sddl
        Assert-ExactState $Path $Bytes $Sddl
    } finally {
        if ($restoreTemp -and (Test-Path -LiteralPath $restoreTemp)) { Remove-Item -LiteralPath $restoreTemp -Force -ErrorAction SilentlyContinue }
    }
}

function Invoke-SimulatedFailure([string] $Point) {
    if ($SimulationFailure -eq $Point) { throw "Fallo simulado en punto controlado: $Point" }
}

if (-not (Test-Path -LiteralPath $EnvPath -PathType Leaf)) { throw "No existe .env: $EnvPath" }
if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) { throw "No existe BackupRoot: $BackupRoot" }
if ($TestOnlyFakeKeys -and $env:IA0365_TEST_MODE -ne '1') { throw 'TestOnlyFakeKeys requiere IA0365_TEST_MODE=1.' }
if ((Get-BroadAllowRules $EnvPath).Count -gt 0) { throw 'El .env tiene permisos Allow para un principal amplio; se aborta.' }
if ((Get-BroadAllowRules $BackupRoot).Count -gt 0) { throw 'BackupRoot tiene permisos Allow amplios; corregir ACL antes de usarlo.' }

$originalBytes = [IO.File]::ReadAllBytes($EnvPath)
$originalSddl = (Get-Acl -LiteralPath $EnvPath).Sddl
$encoding = Get-TextEncoding $originalBytes
$originalContent = $encoding.GetString($originalBytes)
Assert-NoDuplicateEnvKeys $originalContent

if (-not $PSCmdlet.ShouldProcess($EnvPath, 'Actualizar variables IA con respaldo protegido y reemplazo transaccional')) { return }

try {
    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $script:BackupPath = Join-Path $BackupRoot ('voice_keys_' + $timestamp)
    if (Test-Path -LiteralPath $script:BackupPath) { throw "El respaldo ya existe: $script:BackupPath" }
    New-Item -ItemType Directory -Path $script:BackupPath -Force | Out-Null
    Set-PrivateDirectoryAcl $script:BackupPath

    $backupEnv = Join-Path $script:BackupPath '.env.original'
    [IO.File]::WriteAllBytes($backupEnv, [byte[]]@())
    $backupEnvSddl = (Get-Acl -LiteralPath $backupEnv).Sddl
    [IO.File]::WriteAllBytes($backupEnv, $originalBytes)
    [IO.File]::WriteAllText((Join-Path $script:BackupPath 'original.sha256'), (Get-BytesHash $originalBytes), (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText((Join-Path $script:BackupPath 'original.sddl'), $originalSddl, (New-Object Text.UTF8Encoding($false)))
    Assert-ExactState $backupEnv $originalBytes $backupEnvSddl

    if ($TestOnlyFakeKeys) {
        $gemini = 'IA0365_TEST_GEMINI_KEY'
        $groq = 'IA0365_TEST_GROQ_KEY'
    } else {
        $gemini = Read-SecretText 'GEMINI_API_KEY (entrada oculta)'
        $groq = Read-SecretText 'GROQ_API_KEY (entrada oculta)'
    }
    if ([string]::IsNullOrWhiteSpace($gemini) -or [string]::IsNullOrWhiteSpace($groq)) { throw 'Las dos claves son obligatorias; no se modificó .env.' }

    $candidate = $originalContent
    $candidate = Upsert-EnvLine $candidate 'GEMINI_API_KEY' $gemini
    $candidate = Upsert-EnvLine $candidate 'GEMINI_MODEL' 'gemini-2.5-flash'
    $candidate = Upsert-EnvLine $candidate 'GROQ_API_KEY' $groq
    $candidate = Upsert-EnvLine $candidate 'GROQ_TRANSCRIPTION_MODEL' 'whisper-large-v3-turbo'
    $candidate = Upsert-EnvLine $candidate 'GROQ_CHAT_MODEL' 'openai/gpt-oss-20b'
    Assert-Candidate $originalContent $candidate
    $candidateBytes = $encoding.GetBytes($candidate)
    $script:TempPath = New-SafeTempFile (Split-Path -Parent $EnvPath) $candidateBytes $originalSddl
    Invoke-SimulatedFailure 'BeforeReplace'

    $script:ModificationStarted = $true
    $replaceBackup = Join-Path $script:BackupPath 'replace-original.env'
    [IO.File]::Replace($script:TempPath, $EnvPath, $replaceBackup, $true)
    $script:TempPath = $null
    Set-SddlExact $EnvPath $originalSddl
    Invoke-SimulatedFailure 'AfterReplaceBeforeVerify'
    $actualContent = $encoding.GetString([IO.File]::ReadAllBytes($EnvPath))
    Assert-Candidate $originalContent $actualContent
    if ((Get-Acl -LiteralPath $EnvPath).Sddl -ne $originalSddl) { throw 'La ACL del .env cambió después del reemplazo.' }
    Invoke-SimulatedFailure 'AfterVerify'
    Write-Output "Variables IA actualizadas con respaldo protegido: $script:BackupPath"
    Write-Output 'No se mostraron valores, no se reinició FastAPI_IoT y la ACL original se conservó.'
} catch {
    $failure = $_
    if ($script:ModificationStarted) {
        try {
            Restore-Original $EnvPath (Split-Path -Parent $EnvPath) $script:BackupPath $originalBytes $originalSddl
            Write-Output 'La modificación fallida fue revertida; SHA-256 y SDDL originales verificados.'
        } catch {
            throw "Fallo crítico: no se pudo restaurar .env exactamente. Original=$($failure.Exception.Message); Restauración=$($_.Exception.Message)"
        }
    }
    throw
} finally {
    if ($script:TempPath -and (Test-Path -LiteralPath $script:TempPath)) { Remove-Item -LiteralPath $script:TempPath -Force -ErrorAction SilentlyContinue }
    $gemini = $null
    $groq = $null
    $candidate = $null
    $originalContent = $null
    $originalBytes = $null
}
