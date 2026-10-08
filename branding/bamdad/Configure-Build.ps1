param([string]$IdServer, [string]$RelayServer, [string]$ServerKey)
$ErrorActionPreference = 'Stop'
if (-not $IdServer) { $IdServer = Read-Host 'ID server hostname' }
if (-not $RelayServer) { $RelayServer = Read-Host 'Relay server hostname:port' }
if (-not $ServerKey) { $ServerKey = Read-Host 'Server public key' }
foreach ($address in @($IdServer, $RelayServer)) {
    if ($address -notmatch '^[A-Za-z0-9.\-\[\]:]{1,253}$') { throw 'Invalid server address.' }
}
if ([Convert]::FromBase64String($ServerKey).Length -ne 32) { throw 'Expected a 32-byte server public key.' }
$password = Read-Host 'Default permanent remote password (hidden)' -AsSecureString
$pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
try {
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    if (-not $plain -or $plain.Length -gt 128) { throw 'Password must contain 1 to 128 characters.' }
    $salt = [Guid]::NewGuid().ToString('N')
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = '00' + [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($plain + $salt))) }
    finally { $sha.Dispose() }
    $settings = @{ id_server = $IdServer; relay_server = $RelayServer; server_key = $ServerKey; password_hash = $hash; password_salt = $salt }
    $privateDirectory = Join-Path $PSScriptRoot 'private'
    New-Item -ItemType Directory -Force $privateDirectory | Out-Null
    [IO.File]::WriteAllText((Join-Path $privateDirectory 'build-settings.json'), ($settings | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    $password.Dispose()
    $plain = $null
}
Write-Host 'Private build settings saved. This directory must not be committed or uploaded.'
