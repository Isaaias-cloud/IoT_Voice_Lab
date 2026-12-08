param([string]$Root = 'C:\voice-api', [string]$Output = 'C:\voice-api\SHA256SUMS.txt')
$ErrorActionPreference = 'Stop'
Get-ChildItem -LiteralPath $Root -Recurse -File | Where-Object { $_.FullName -notmatch '\\.venv\\|\\.env$|__pycache__' } | Get-FileHash -Algorithm SHA256 | ForEach-Object { "$($_.Hash)  $($_.Path)" } | Set-Content -LiteralPath $Output -Encoding UTF8
Write-Output "Inventario escrito en $Output"
