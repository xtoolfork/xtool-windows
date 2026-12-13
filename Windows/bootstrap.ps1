# Dot-source this script so the build tools remain available in this shell.
[CmdletBinding()]
param(
    [string]$VcpkgRoot = $(if ($env:VCPKG_ROOT) { $env:VCPKG_ROOT } else { Join-Path $env:USERPROFILE 'projects/vcpkg' }),
    [string]$ToolsRoot = $(if ($env:XTOOL_WIN_TOOLS) { $env:XTOOL_WIN_TOOLS } else { Join-Path $env:USERPROFILE 'projects/xtool-win-tools' }),
    [string]$BinaryAssets,
    [switch]$ConfigureWindows
)

& {
    param($VcpkgRoot, $ToolsRoot, $ConfigureWindows)
    $ErrorActionPreference = 'Stop'
    function Invoke-Native {
        param([string]$Exe, [Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
        & $Exe @Arguments
        if ($LASTEXITCODE -ne 0) { throw "$Exe exited with code $LASTEXITCODE" }
    }
    $repo = Split-Path $PSScriptRoot -Parent
    $git = (Get-Command git.exe -ErrorAction Stop).Source
    $swift = (Get-Command swift.exe -ErrorAction Stop).Source
    $versionText = Invoke-Native $swift --version | Out-String
    if ($versionText -notmatch 'Swift version (\d+\.\d+(?:\.\d+)?)' -or [version]$Matches[1] -lt [version]'6.4') {
        throw "Swift 6.4 or newer is required: $versionText"
    }
    $swiftVersion = $Matches[1]
    $swiftRoot = if ($env:XTOOL_SWIFT_ROOT) { $env:XTOOL_SWIFT_ROOT } else {
        (Get-Item -LiteralPath $swift).Directory.Parent.Parent.Parent.Parent.FullName
    }

    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    $vs = Invoke-Native $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (!$vs) { throw 'Install Visual Studio Build Tools with MSVC x64 and a Windows SDK.' }

    $developerPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
    $longPaths = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
    if ($ConfigureWindows) {
        if (!(Test-Path $developerPath)) { New-Item -Path $developerPath | Out-Null }
        New-ItemProperty -Path $developerPath -Name AllowDevelopmentWithoutDevLicense -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $longPaths -Name LongPathsEnabled -PropertyType DWord -Value 1 -Force | Out-Null
    }
    if ((Get-ItemPropertyValue $developerPath AllowDevelopmentWithoutDevLicense -ErrorAction SilentlyContinue) -ne 1 -or
        (Get-ItemPropertyValue $longPaths LongPathsEnabled -ErrorAction SilentlyContinue) -ne 1) {
        throw 'Enable Developer Mode and long paths, or run bootstrap with -ConfigureWindows from an elevated PowerShell.'
    }
    if ((Invoke-Native $git --version | Out-String) -notmatch '\.windows\.') {
        throw 'Git for Windows is required.'
    }
    Invoke-Native $git -C $repo config core.longpaths true

    $vcvars = Join-Path $vs 'VC/Auxiliary/Build/vcvars64.bat'
    if (!$env:INCLUDE -or !$env:LIB -or $env:VSCMD_ARG_TGT_ARCH -ne 'x64') {
        $variables = Invoke-Native $env:ComSpec /d /c ('call "{0}" >nul && set' -f $vcvars)
        foreach ($line in $variables) {
            if ($line -match '^([^=]+)=(.*)$') {
                [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
            }
        }
    }
    if (!$env:INCLUDE -or !$env:LIB -or !$env:WindowsSdkDir) { throw 'MSVC or Windows SDK environment is missing.' }

    $vcpkgRevision = 'c424a39c3297a88fd83c6c797fcc3be932afed2a'
    if (!(Test-Path (Join-Path $VcpkgRoot 'bootstrap-vcpkg.bat'))) {
        if (Test-Path $VcpkgRoot) { throw "Invalid vcpkg checkout: $VcpkgRoot" }
        Invoke-Native $git clone --no-checkout https://github.com/microsoft/vcpkg.git $VcpkgRoot
        Invoke-Native $git -C $VcpkgRoot checkout --detach $vcpkgRevision
    }
    $vcpkg = Join-Path $VcpkgRoot 'vcpkg.exe'
    if (!(Test-Path $vcpkg)) {
        Invoke-Native (Join-Path $VcpkgRoot 'bootstrap-vcpkg.bat') -disableMetrics
    }
    $env:VCPKG_ROOT = (Resolve-Path $VcpkgRoot).Path
    $env:VCPKG_DISABLE_METRICS = '1'
    Push-Location $VcpkgRoot
    try {
        Invoke-Native $vcpkg install libimobiledevice libimobiledevice-glue libplist libusbmuxd openssl pkgconf liblzma zlib --triplet x64-windows "--overlay-ports=$repo/Windows/vcpkg-ports"
    } finally { Pop-Location }
    $installed = Join-Path $VcpkgRoot 'installed/x64-windows'
    $pkgconf = Join-Path $installed 'tools/pkgconf'
    New-Item -ItemType Directory -Force $ToolsRoot,(Join-Path $ToolsRoot 'lib') | Out-Null
    Copy-Item (Join-Path $pkgconf 'pkgconf.exe') (Join-Path $ToolsRoot 'pkg-config.exe') -Force
    Copy-Item (Join-Path $pkgconf 'pkgconf-*.dll') $ToolsRoot -Force
    Copy-Item (Join-Path $installed 'lib/libz.lib') (Join-Path $ToolsRoot 'lib/zlib.lib') -Force
    $env:XTOOL_WIN_TOOLS = (Resolve-Path $ToolsRoot).Path
    $env:PKG_CONFIG_PATH = Join-Path $installed 'lib/pkgconfig'
    $runtime = Join-Path $swiftRoot "Runtimes/$swiftVersion/usr/bin"
    $swiftSDK = Join-Path $swiftRoot "Platforms/$swiftVersion/Windows.platform/Developer/SDKs/Windows.sdk"
    if (!(Test-Path -LiteralPath $swiftSDK -PathType Container)) {
        throw "Swift Windows SDK not found: $swiftSDK (override XTOOL_SWIFT_ROOT if needed)"
    }
    $env:SDKROOT = $swiftSDK
    $testing = Join-Path $swiftRoot "Platforms/$swiftVersion/Windows.platform/Developer/Library/Testing-$swiftVersion/usr/bin64"
    if (!(Test-Path (Join-Path $testing 'Testing.dll'))) {
        $testing = Join-Path $swiftRoot "Platforms/$swiftVersion/Windows.platform/Developer/Library/Testing-$swiftVersion/usr/bin"
    }
    $xctest = Join-Path $swiftRoot "Platforms/$swiftVersion/Windows.platform/Developer/Library/XCTest-$swiftVersion/usr/bin64"
    foreach ($dll in @((Join-Path $runtime 'swiftCore.dll'), (Join-Path $testing 'Testing.dll'), (Join-Path $xctest 'XCTest.dll'))) {
        if (!(Test-Path $dll)) { throw "Swift runtime component not found: $dll (override XTOOL_SWIFT_ROOT if needed)" }
    }
    $env:XTOOL_SWIFT_RUNTIME = $runtime
    $env:Path = (@($ToolsRoot, (Join-Path $installed 'bin'), $runtime, $testing, $xctest) + ($env:Path -split ';') |
        Where-Object { $_ } | Select-Object -Unique) -join ';'
} $VcpkgRoot $ToolsRoot $ConfigureWindows

# swift-build uses SwiftDriver, not SwiftDriverExecution. Skip the latter's
# release/6.4.x dependency so swift-build can pin our Windows llbuild revision.
$env:SWIFT_DRIVER_LLBUILD_FWK = '1'
$XToolWinFlags = @(
    '-Xcc', '-D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH',
    '-Xcxx', '-D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH',
    '-Xswiftc', "-L$env:XTOOL_WIN_TOOLS/lib"
)

if ([bool]$env:XTOOL_RCODESIGN_URL -ne [bool]$env:XTOOL_RCODESIGN_SHA256) {
    throw 'Set both XTOOL_RCODESIGN_URL and XTOOL_RCODESIGN_SHA256'
}
$repo = Split-Path $PSScriptRoot -Parent
if ($BinaryAssets) {
    $BinaryAssets = (Resolve-Path $BinaryAssets).Path
    Push-Location $repo
    try {
        swift package resolve
        if ($LASTEXITCODE) { throw 'swift package resolve failed' }
        if (!(Test-Path 'Packages/swift-rcodesign/.git')) {
            swift package edit swift-rcodesign
            if ($LASTEXITCODE) { throw 'Unable to edit swift-rcodesign before preparing its Windows artifact' }
        }
    } finally { Pop-Location }
    $env:XTOOL_RCODESIGN_LOCAL = '1'
    Expand-Archive (Join-Path $BinaryAssets 'RCodesignBinary-windows-x64.artifactbundle.zip') (Join-Path $repo 'Packages/swift-rcodesign/out') -Force
    $idevice = Join-Path $repo '.build/windows-dependencies/swift-idevice'
    Expand-Archive (Join-Path $BinaryAssets 'swift-idevice-source.zip') $idevice -Force
    Expand-Archive (Join-Path $BinaryAssets 'CIdeviceBinary-windows-x64.artifactbundle.zip') (Join-Path $idevice 'out') -Force
    $env:XTOOL_IDEVICE_LOCAL = '1'
    $env:XTL_IDEVICE_PATH = $idevice
} elseif ($env:XTOOL_RCODESIGN_LOCAL -eq '1') {
    & (Join-Path $PSScriptRoot 'build-rcodesign.ps1')
}

