#Requires -RunAsAdministrator
param([switch]$SkipVisualStudio)
$ErrorActionPreference = 'Stop'
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$toolsRoot = Join-Path $project '.bamdad-build'
$downloads = Join-Path $toolsRoot 'downloads'
New-Item -ItemType Directory -Force $downloads | Out-Null
function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command failed: $LASTEXITCODE" }
}
function Get-Download([string]$Url, [string]$Name) {
    $path = Join-Path $downloads $Name
    if (-not (Test-Path $path)) { Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $path }
    return $path
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'Install Git for Windows and reopen Administrator PowerShell, then run this script again.' }
$python = Get-Command python -ErrorAction SilentlyContinue
if (-not $python -or $python.Source -like '*WindowsApps*') { throw 'Install Python 3.12 with Add to PATH and reopen Administrator PowerShell.' }
if (-not $SkipVisualStudio -and -not (Test-Path "$toolsRoot/vs/VC/Auxiliary/Build/vcvarsall.bat")) {
    $vsInstaller = Get-Download 'https://aka.ms/vs/17/release/vs_BuildTools.exe' 'vs_BuildTools.exe'
    if ((Get-AuthenticodeSignature $vsInstaller).Status -ne 'Valid') { throw 'Visual Studio installer signature is invalid.' }
    $arguments = '--quiet --wait --norestart --nocache --installPath "' + "$toolsRoot/vs" + '" --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --add Microsoft.VisualStudio.Component.VC.Llvm.Clang --add Microsoft.VisualStudio.Component.VC.CMake.Project'
    $process = Start-Process -FilePath $vsInstaller -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden
    if ($process.ExitCode -notin @(0,3010)) { throw "Visual Studio setup failed: $($process.ExitCode)" }
    if ($process.ExitCode -eq 3010) { throw 'Visual Studio requires a restart. Restart Windows, then rerun this script.' }
}
$env:CARGO_HOME = "$toolsRoot/cargo"
$env:RUSTUP_HOME = "$toolsRoot/rustup"
if (-not (Test-Path "$toolsRoot/cargo/bin/rustup.exe")) {
    $rustup = Get-Download 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe' 'rustup-init.exe'
    $checksum = Get-Download 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe.sha256' 'rustup-init.sha256'
    $expected = (Get-Content $checksum -Raw).Trim().Split(' ')[0]
    if ((Get-FileHash $rustup -Algorithm SHA256).Hash -ne $expected) { throw 'rustup checksum mismatch; inspect the downloaded files before retrying.' }
    Invoke-Checked $rustup @('-y','--no-modify-path','--default-toolchain','stable','--profile','minimal')
}
$env:PATH = "$toolsRoot/cargo/bin;" + $env:PATH
Invoke-Checked 'rustup' @('toolchain','install','stable')
Invoke-Checked 'rustup' @('target','add','x86_64-pc-windows-msvc','--toolchain','stable')
if (-not (Test-Path "$toolsRoot/sdk/flutter/bin/flutter.bat")) {
    $flutterArchive = Get-Download 'https://storage.googleapis.com/flutter_infra_release/flutter/stable/windows/flutter_windows_3.24.5-stable.zip' 'flutter-3.24.5.zip'
    if ((Get-FileHash $flutterArchive -Algorithm SHA256).Hash -ne 'B8A7485ACD3C6FB23A76B7AC09F89E8D93D62FBFF7147C6F5F8C5686D949EEAC') { throw 'Flutter archive checksum mismatch.' }
    Expand-Archive -LiteralPath $flutterArchive -DestinationPath "$toolsRoot/sdk"
}
if (-not (Test-Path "$toolsRoot/sdk/nasm/nasm-3.01/nasm.exe")) {
    $nasmArchive = Get-Download 'https://www.nasm.us/pub/nasm/releasebuilds/3.01/win64/nasm-3.01-win64.zip' 'nasm-3.01.zip'
    Expand-Archive -LiteralPath $nasmArchive -DestinationPath "$toolsRoot/sdk/nasm"
}
if (-not (Test-Path "$toolsRoot/python/Scripts/python.exe")) { Invoke-Checked 'python' @('-m','venv',"$toolsRoot/python") }
if (-not (Test-Path "$toolsRoot/vcpkg/.git")) { Invoke-Checked 'git' @('clone','https://github.com/microsoft/vcpkg.git',"$toolsRoot/vcpkg") }
Invoke-Checked 'git' @('-C',"$toolsRoot/vcpkg",'checkout','9e593bb18ea69cc5095e012465dcd675a822ed0d')
Invoke-Checked "$toolsRoot/vcpkg/bootstrap-vcpkg.bat" @('-disableMetrics')
. "$PSScriptRoot/environment.ps1"
Set-Location $project
Invoke-Checked 'flutter' @('precache','--windows')
$engine = Get-Download 'https://github.com/rustdesk/engine/releases/download/main/windows-x64-release.zip' 'windows-x64-release.zip'
if ((Get-FileHash $engine -Algorithm SHA256).Hash -ne 'EC8CABF36EE4FF24C8D98DE25B00E70781EB03876265AEE84D0FE554A110036E') {
    throw 'Upstream engine archive changed. Use the archived engine matching the documented SHA256; do not silently replace it.'
}
Expand-Archive -LiteralPath $engine -DestinationPath "$downloads/custom-engine" -Force
Copy-Item "$downloads/custom-engine/*" "$toolsRoot/sdk/flutter/bin/cache/artifacts/engine/windows-x64-release/" -Force
$patch = Join-Path $project '.github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff'
& git -C "$toolsRoot/sdk/flutter" apply --reverse --check $patch 2>$null
if ($LASTEXITCODE -ne 0) { Invoke-Checked 'git' @('-C',"$toolsRoot/sdk/flutter",'apply',$patch) }
Invoke-Checked 'cargo' @('+stable','install','cargo-expand','--version','1.0.95','--locked')
Invoke-Checked 'cargo' @('+stable','install','flutter_rust_bridge_codegen','--version','1.80.1','--features','uuid','--locked')
Invoke-Checked "$env:VCPKG_ROOT/vcpkg.exe" @('install','--classic','libvpx','libyuv','opus','aom','--triplet','x64-windows-static','--overlay-ports=res/vcpkg','--overlay-triplets=res/vcpkg-triplets')
Invoke-Checked 'python' @('-m','pip','install','-r','libs/portable/requirements.txt')
& "$PSScriptRoot/build.ps1" -CheckOnly
Write-Host 'Tool setup complete. Ensure hbb_common is at the documented commit, run Configure-Build.ps1, then build.ps1.'
