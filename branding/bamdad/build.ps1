param([switch]$CheckOnly, [switch]$ResumePackaging)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/environment.ps1"
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
Set-Location $root
$missing = @()
foreach ($tool in @('cargo', 'flutter', 'python', 'cmake', 'clang', 'nasm', 'flutter_rust_bridge_codegen')) {
    $command = Get-Command $tool -ErrorAction SilentlyContinue
    if (-not $command -or $command.Source -like '*\WindowsApps\python.exe') { $missing += $tool }
}
if (-not (Test-Path 'libs/hbb_common/Cargo.toml')) { $missing += 'hbb_common (229b904508364c8997aad0fb5af57effac859f60)' }
if (-not $env:VCPKG_ROOT -or -not (Test-Path "$env:VCPKG_ROOT/installed/x64-windows-static/lib")) {
    $missing += 'VCPKG_ROOT with x64-windows-static dependencies'
}
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
if (-not (Test-Path $vswhere) -or -not (& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath)) {
    $missing += 'Visual Studio C++ build tools and Windows SDK'
}
if ($missing.Count) { throw ('Missing build prerequisites: ' + ($missing -join ', ')) }
if ($CheckOnly) { Write-Host 'Build prerequisites located.'; return }
$privateSettingsPath = Join-Path $PSScriptRoot 'private/build-settings.json'
if (-not (Test-Path $privateSettingsPath)) { throw 'Run branding/bamdad/Configure-Build.ps1 first to create private build settings.' }
$privateSettings = Get-Content -LiteralPath $privateSettingsPath -Raw | ConvertFrom-Json
$buildVariables = @{
    BAMDAD_ID_SERVER = $privateSettings.id_server
    BAMDAD_RELAY_SERVER = $privateSettings.relay_server
    BAMDAD_SERVER_KEY = $privateSettings.server_key
    BAMDAD_PASSWORD_HASH = $privateSettings.password_hash
    BAMDAD_PASSWORD_SALT = $privateSettings.password_salt
}
foreach ($name in $buildVariables.Keys) {
    if (-not $buildVariables[$name]) { throw "Private build setting is missing: $name" }
}

function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command failed with exit code $LASTEXITCODE" }
}

& "$PSScriptRoot/prepare-icon.ps1"
$assets = @{
    'flutter/assets/logo.png' = 'logo-horizontal.png'
    'flutter/assets/icon.png' = 'symbol-v2.png'
    'flutter/windows/runner/resources/app_icon.ico' = 'app.ico'
    'res/icon.ico' = 'app.ico'
    'res/tray-icon.ico' = 'app.ico'
    'libs/portable/src/res/label.png' = 'logo-horizontal.png'
}
$uiFiles = @(
    'flutter/lib/common.dart',
    'flutter/lib/common/widgets/toolbar.dart',
    'flutter/lib/desktop/pages/desktop_home_page.dart',
    'flutter/lib/desktop/pages/desktop_setting_page.dart',
    'flutter/lib/desktop/pages/install_page.dart',
    'flutter/lib/desktop/pages/connection_page.dart',
    'flutter/lib/desktop/widgets/tabbar_widget.dart',
    'src/platform/windows.rs'
)
$originals = @{}
$runner = 'flutter/windows/runner/Runner.rc'
foreach ($path in (@($assets.Keys) + @($runner, 'libs/portable/Cargo.toml') + $uiFiles)) {
    $originals[$path] = if (Test-Path $path) { [IO.File]::ReadAllBytes((Join-Path $root $path)) } else { $null }
}
try {
    $previousBuildVariables = @{}
    foreach ($name in $buildVariables.Keys) {
        $previousBuildVariables[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $buildVariables[$name], 'Process')
    }
    foreach ($path in $uiFiles) {
        $content = [IO.File]::ReadAllText((Join-Path $root $path))
        $content = [regex]::Replace($content, '([''"])https://(?:rustdesk\.com|github\.com/rustdesk/rustdesk/(?:issues|releases))[^''"\r\n]*\1', '$1https://BamdadDesk.ir$1')
        $content = $content.Replace('"RustDesk Output"', '"BamdadDesk Output"')
        if ($path.EndsWith('tabbar_widget.dart')) {
            $content = $content.Replace('"RustDesk"', '"BamdadDesk"')
        }
        [IO.File]::WriteAllText((Join-Path $root $path), $content, [Text.UTF8Encoding]::new($false))
    }
    foreach ($path in $assets.Keys) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $assets[$path]) -Destination $path -Force }
    foreach ($path in @($runner, 'libs/portable/Cargo.toml')) {
        $content = [IO.File]::ReadAllText((Join-Path $root $path))
        $content = $content.Replace('"RustDesk Remote Desktop"', '"BamdadDesk Remote Desktop"').Replace('"RustDesk"', '"BamdadDesk"')
        [IO.File]::WriteAllText((Join-Path $root $path), $content, [Text.UTF8Encoding]::new($false))
    }
    if (-not $ResumePackaging) {
    Push-Location flutter
    try { Invoke-Checked 'flutter' @('pub', 'get') } finally { Pop-Location }
    $previousRustLog = $env:RUST_LOG
    try {
        $env:RUST_LOG = 'info'
        Invoke-Checked 'flutter_rust_bridge_codegen' @('--rust-input', './src/flutter_ffi.rs', '--dart-output', './flutter/lib/generated_bridge.dart', '--c-output', './flutter/macos/Runner/bridge_generated.h', '--llvm-path', (Split-Path $env:LIBCLANG_PATH -Parent))
    } finally { $env:RUST_LOG = $previousRustLog }
    Invoke-Checked 'cargo' @('+stable', 'build', '--locked', '--release', '--lib', '--features', 'flutter,bamdad')
    Push-Location flutter
    try { Invoke-Checked 'flutter' @('build', 'windows', '--release', '--dart-define=BAMDAD_BRANDING=true') } finally { Pop-Location }
    $bundle = Join-Path $root 'flutter/build/windows/x64/runner/Release'
    Move-Item -LiteralPath (Join-Path $bundle 'rustdesk.exe') -Destination (Join-Path $bundle 'BamdadDesk.exe') -Force
    }
    $bundle = Join-Path $root 'flutter/build/windows/x64/runner/Release'
    if (-not (Test-Path (Join-Path $bundle 'BamdadDesk.exe')) -or -not (Test-Path (Join-Path $bundle 'librustdesk.dll'))) {
        throw 'Build the BamdadDesk Windows bundle before resuming packaging.'
    }
    Invoke-Checked 'cargo' @('+stable', 'build', '--locked', '--release', '-p', 'dylib_virtual_display')
    Copy-Item -LiteralPath 'target/release/deps/dylib_virtual_display.dll' -Destination $bundle -Force
    Invoke-Checked 'python' @('-m', 'pip', 'install', '-r', 'libs/portable/requirements.txt')
    Invoke-Checked 'python' @('libs/portable/generate.py', '-f', $bundle, '-o', 'libs/portable', '-e', (Join-Path $bundle 'BamdadDesk.exe'))
    New-Item -ItemType Directory -Force 'dist/BamdadDesk' | Out-Null
    Copy-Item 'target/release/rustdesk-portable-packer.exe' 'dist/BamdadDesk/BamdadDesk.exe' -Force
    Copy-Item 'LICENCE' 'dist/BamdadDesk/LICENCE' -Force
    $releaseHash = (Get-FileHash 'dist/BamdadDesk/BamdadDesk.exe' -Algorithm SHA256).Hash
    [IO.File]::WriteAllText((Join-Path $root 'dist/BamdadDesk/SHA256.txt'), "$releaseHash  BamdadDesk.exe`n", [Text.UTF8Encoding]::new($false))
    Write-Host "BamdadDesk.exe SHA256: $releaseHash"
} finally {
    foreach ($name in $previousBuildVariables.Keys) {
        [Environment]::SetEnvironmentVariable($name, $previousBuildVariables[$name], 'Process')
    }
    foreach ($path in $originals.Keys) {
        if ($null -eq $originals[$path]) {
            if (Test-Path $path) { Remove-Item -LiteralPath $path -Force }
        } else {
            [IO.File]::WriteAllBytes((Join-Path $root $path), $originals[$path])
        }
    }
}
