$bamdadBuildRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../.bamdad-build'))
if (Test-Path "$bamdadBuildRoot/cargo/bin/cargo.exe") {
    $env:CARGO_HOME = "$bamdadBuildRoot/cargo"
    $env:RUSTUP_HOME = "$bamdadBuildRoot/rustup"
}
$bamdadToolPaths = @(
    "$env:USERPROFILE/.cache/codex-runtimes/codex-primary-runtime/dependencies/native/git/cmd",
    "$bamdadBuildRoot/cargo/bin",
    "$bamdadBuildRoot/python/Scripts",
    "$bamdadBuildRoot/sdk/flutter/bin",
    "$bamdadBuildRoot/sdk/nasm/nasm-3.01",
    "$bamdadBuildRoot/vs/VC/Tools/Llvm/x64/bin",
    "$bamdadBuildRoot/vs/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin"
) | Where-Object { Test-Path $_ }
$env:PATH = ($bamdadToolPaths -join ';') + ';' + $env:PATH
$env:PUB_CACHE = "$bamdadBuildRoot/pub-cache"
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:CI = 'true'
$bamdadDevShell = "$bamdadBuildRoot/vs/Common7/Tools/Microsoft.VisualStudio.DevShell.dll"
if ((Test-Path $bamdadDevShell) -and (Test-Path "$bamdadBuildRoot/vs/VC/Auxiliary/Build/vcvarsall.bat")) {
    Import-Module $bamdadDevShell
    Enter-VsDevShell -VsInstallPath "$bamdadBuildRoot/vs" -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64'
}
if (Test-Path "$bamdadBuildRoot/vs/VC/Tools/Llvm/x64/bin/libclang.dll") {
    $env:LIBCLANG_PATH = "$bamdadBuildRoot/vs/VC/Tools/Llvm/x64/bin"
}
if (Test-Path "$bamdadBuildRoot/vcpkg/vcpkg.exe") {
    $env:VCPKG_ROOT = "$bamdadBuildRoot/vcpkg"
    $env:VCPKG_DEFAULT_TRIPLET = 'x64-windows-static'
    $env:VCPKG_DEFAULT_HOST_TRIPLET = 'x64-windows-static'
}
