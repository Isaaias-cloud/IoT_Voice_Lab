#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $EnvPath = 'C:\python-apis\.env'
)

$ErrorActionPreference = 'Stop'

function Get-BroadAllowRules([string] $Path) {
    $acl = Get-Acl -LiteralPath $Path
    $broadSids = @('S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-32-546','S-1-5-7')
    @($acl.Access | Where-Object {
        $sid = 'SID_UNRESOLVED'; try { $sid = $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { $sid = [string]$_.IdentityReference }
        $_.AccessControlType -eq 'Allow' -and $broadSids -contains $sid
    })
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

function Upsert-EnvLine([string] $Content, [string] $Key, [string] $Value) {
    $pattern = '(?m)^(?<prefix>\s*' + [regex]::Escape($Key) + '\s*=\s*).*$'
    $matches = [regex]::Matches($Content, $pattern)
    if ($matches.Count -gt 1) { throw "La variable $Key está duplicada; se aborta sin modificar .env." }
    if ($matches.Count -eq 1) {
        return [regex]::Replace($Content, $pattern, { param($match) $match.Groups['prefix'].Value + $Value }, 1)
    }
    $lineEnding = if ($Content.Contains("`r`n")) { "`r`n" } else { "`n" }
    $prefix = if ($Content.Length -eq 0 -or $Content.EndsWith($lineEnding)) { '' } else { $lineEnding }
    return $Content + $prefix + $Key + '=' + $Value + $lineEnding
}

if (-not (Test-Path -LiteralPath $EnvPath -PathType Leaf)) { throw "No existe .env: $EnvPath" }
if ((Get-BroadAllowRules $EnvPath).Count -gt 0) { throw 'El .env tiene permisos Allow para un principal amplio; se aborta.' }

$originalBytes = [IO.File]::ReadAllBytes($EnvPath)
$originalAcl = Get-Acl -LiteralPath $EnvPath
$encoding = Get-TextEncoding $originalBytes
$content = $encoding.GetString($originalBytes)

if (-not $PSCmdlet.ShouldProcess($EnvPath, 'Actualizar variables IA sin mostrar secretos')) { return }

$gemini = $null
$groq = $null
try {
    $gemini = Read-SecretText 'GEMINI_API_KEY (entrada oculta)'
    $groq = Read-SecretText 'GROQ_API_KEY (entrada oculta)'
    if ([string]::IsNullOrWhiteSpace($gemini) -or [string]::IsNullOrWhiteSpace($groq)) { throw 'Las dos claves son obligatorias y no se escribieron.' }

    $updated = $content
    $updated = Upsert-EnvLine $updated 'GEMINI_API_KEY' $gemini
    $updated = Upsert-EnvLine $updated 'GEMINI_MODEL' 'gemini-2.5-flash'
    $updated = Upsert-EnvLine $updated 'GROQ_API_KEY' $groq
    $updated = Upsert-EnvLine $updated 'GROQ_TRANSCRIPTION_MODEL' 'whisper-large-v3-turbo'
    $updated = Upsert-EnvLine $updated 'GROQ_CHAT_MODEL' 'openai/gpt-oss-20b'

    [IO.File]::WriteAllText($EnvPath, $updated, $encoding)
    $afterAcl = Get-Acl -LiteralPath $EnvPath
    if ($afterAcl.Sddl -ne $originalAcl.Sddl) {
        [IO.File]::WriteAllBytes($EnvPath, $originalBytes)
        Set-Acl -LiteralPath $EnvPath -AclObject $originalAcl
        throw 'La ACL cambió inesperadamente; se restauró el .env original.'
    }

    $verification = Get-Content -LiteralPath $EnvPath
    foreach ($key in @('GEMINI_API_KEY','GEMINI_MODEL','GROQ_API_KEY','GROQ_TRANSCRIPTION_MODEL','GROQ_CHAT_MODEL')) {
        $found = @($verification | Where-Object { $_ -match ('^\s*' + [regex]::Escape($key) + '\s*=\s*(.+?)\s*$') })
        if ($found.Count -ne 1) { throw "Verificación fallida para $key." }
    }
    Write-Output 'Variables IA actualizadas: PRESENTE. No se mostraron valores.'
    Write-Output 'La ACL del .env se conservó y no se copió ningún .env local.'
} catch {
    throw
} finally {
    $gemini = $null
    $groq = $null
    $content = $null
    $updated = $null
}
