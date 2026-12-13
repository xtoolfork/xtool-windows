<#
.SYNOPSIS
    Universal Windows installer for xtool-windows (native iOS development on Windows).
.DESCRIPTION
    One-line install:
      irm https://raw.githubusercontent.com/unkwnunkw0/xtool-windows/windows-2.x/Windows/install.ps1 | iex

    Installs missing prerequisites via winget, enables Developer Mode and Long Paths
    (one UAC prompt if needed), downloads and verifies xtool-windows-x64.zip,
    registers xtool in user PATH and Windows Installed Apps, and runs `xtool doctor`.
#>
[CmdletBinding()]
param(
    [string]$Repo = 'unkwnunkw0/xtool-windows',
    [string]$Tag,
    [string]$Bundle,
    [string]$InstallDir = $(Join-Path $env:LOCALAPPDATA 'xtool'),
    [switch]$SkipPrereqs,
    [switch]$CocoaPods,
    [switch]$ReactNative,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'

function Write-Step([string]$Message) {
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Ok([string]$Message) {
    Write-Host "    [ok] $Message" -ForegroundColor Green
}

function Write-Warn([string]$Message) {
    Write-Host "    [warn] $Message" -ForegroundColor Yellow
}

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-RegistryDWORD([string]$Path, [string]$Name) {
    try {
        return (Get-ItemPropertyValue -Path $Path -Name $Name -ErrorAction Stop)
    } catch {
        return $null
    }
}

function Test-HasMSVC {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (!(Test-Path -LiteralPath $vswhere)) { return $false }
    $path = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
    return [bool]($path -and $path.Trim())
}

function Test-HasPosixShell {
    if (Get-Command sh.exe -ErrorAction SilentlyContinue) { return $true }
    $gitSh = Join-Path $env:ProgramFiles 'Git\usr\bin\sh.exe'
    return (Test-Path -LiteralPath $gitSh)
}

function Test-HasAppleDeviceService {
    $svc = Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
    return ($null -ne $svc)
}

function Test-HasSwift64 {
    $swift = Get-Command swift.exe -ErrorAction SilentlyContinue
    if (!$swift) {
        $candidate = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Programs\Swift\Toolchains\*\usr\bin\swift.exe') -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($candidate) { $swift = $candidate.FullName }
    } else {
        $swift = $swift.Source
    }
    if (!$swift) { return $false }
    $ver = (& $swift --version 2>$null | Out-String)
    return ($ver -match 'Swift version (\d+\.\d+(?:\.\d+)?)' -and [version]$Matches[1] -ge [version]'6.4')
}

function Install-WingetPackage([string]$Id, [string]$Label, [string]$Source = '', [string]$Override = '') {
    Write-Step "Installing $Label ($Id)..."
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (!$winget) {
        throw "winget is not available. Please install $Label manually and re-run this installer."
    }
    $args = @('install', '--id', $Id, '-e', '--accept-source-agreements', '--accept-package-agreements')
    if ($Source) { $args += @('-s', $Source) }
    if ($Override) { $args += @('--override', $Override) }
    & $winget.Source @args
    if ($LASTEXITCODE -notin 0, -1978335189) {
        Write-Warn "winget exited with code $LASTEXITCODE for $Label (continuing; check `xtool doctor` at the end)."
    }
}

function Enable-WindowsDevSettings {
    $devKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
    $fsKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
    $needDev = (Get-RegistryDWORD $devKey 'AllowDevelopmentWithoutDevLicense') -ne 1
    $needLong = (Get-RegistryDWORD $fsKey 'LongPathsEnabled') -ne 1
    if (!$needDev -and !$needLong) {
        Write-Ok 'Developer Mode and Long Paths are already enabled.'
        return
    }
    Write-Step 'Enabling Windows Developer Mode and Long Paths (requires Administrator)...'
    $cmd = @(
        "if (!(Test-Path '$devKey')) { New-Item -Path '$devKey' -Force | Out-Null }",
        "New-ItemProperty -Path '$devKey' -Name AllowDevelopmentWithoutDevLicense -PropertyType DWord -Value 1 -Force | Out-Null",
        "New-ItemProperty -Path '$fsKey' -Name LongPathsEnabled -PropertyType DWord -Value 1 -Force | Out-Null"
    ) -join '; '
    if (Test-IsAdmin) {
        Invoke-Expression $cmd
    } else {
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
        $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded) -Verb RunAs -Wait -PassThru
        if ($proc.ExitCode -ne 0) {
            Write-Warn 'Could not enable Developer Mode / Long Paths automatically. Enable them manually in Windows Settings.'
            return
        }
    }
    Write-Ok 'Developer Mode and Long Paths enabled.'
}

function Resolve-ReleaseAsset([string]$Repo, [string]$Tag) {
    $headers = @{ 'User-Agent' = 'xtool-windows-installer' }
    $releases = if ($Tag) {
        @(Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/tags/$Tag" -Headers $headers)
    } else {
        @(Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases?per_page=20" -Headers $headers)
    }
    foreach ($rel in $releases) {
        $zipAsset = $rel.assets | Where-Object { $_.name -eq 'xtool-windows-x64.zip' } | Select-Object -First 1
        if ($zipAsset) {
            $shaAsset = $rel.assets | Where-Object { $_.name -eq 'xtool-windows-x64.zip.sha256' } | Select-Object -First 1
            return [pscustomobject]@{
                Tag    = $rel.tag_name
                ZipUrl = $zipAsset.browser_download_url
                ShaUrl = if ($shaAsset) { $shaAsset.browser_download_url } else { $null }
            }
        }
    }
    throw "No release containing xtool-windows-x64.zip found in $Repo."
}

function Add-ToUserPath([string]$Directory) {
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $entries = @($userPath -split ';' | Where-Object { $_ -and $_.Trim() })
    $normalized = $Directory.TrimEnd('\')
    if ($entries | Where-Object { $_.TrimEnd('\') -ieq $normalized }) {
        Write-Ok "$Directory is already on user PATH."
    } else {
        $newPath = (@($normalized) + $entries) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
        Write-Ok "Added $normalized to user PATH."
    }
    if (($env:Path -split ';') -notcontains $normalized) {
        $env:Path = "$normalized;$env:Path"
    }
    # Broadcast WM_SETTINGCHANGE so Explorer and new terminals pick up PATH immediately.
    try {
        Add-Type -Namespace Win32 -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@ -ErrorAction SilentlyContinue
        $result = [UIntPtr]::Zero
        [void][Win32.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x001A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)
    } catch {}
}

function Register-InstalledApp([string]$InstallDir, [string]$Version, [string]$Repo) {
    $uninstallScript = Join-Path $InstallDir 'uninstall.ps1'
    @'
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$installDir = $PSScriptRoot
$binDir = (Join-Path $installDir 'bin').TrimEnd('\')
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$filtered = @($userPath -split ';' | Where-Object { $_ -and $_.TrimEnd('\') -ine $binDir })
[Environment]::SetEnvironmentVariable('Path', ($filtered -join ';'), 'User')
Remove-Item -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\xtool-windows' -Force -ErrorAction SilentlyContinue
Write-Host "Removed xtool-windows from PATH and Installed Apps. Removing $installDir..."
$cleanup = "Start-Sleep -Seconds 1; Remove-Item -LiteralPath '$installDir' -Recurse -Force -ErrorAction SilentlyContinue"
Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-WindowStyle', 'Hidden', '-Command', $cleanup)
'@ | Set-Content -LiteralPath $uninstallScript -Encoding utf8

    $regPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\xtool-windows'
    New-Item -Path $regPath -Force | Out-Null
    $sizeKB = [int](((Get-ChildItem -LiteralPath $InstallDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum) / 1KB)
    $props = @{
        DisplayName     = 'xtool for Windows'
        DisplayVersion  = $Version
        Publisher       = 'unkwnunkw0 (upstream: xtool-org)'
        InstallLocation = $InstallDir
        DisplayIcon     = (Join-Path $InstallDir 'bin\xtool.exe')
        UninstallString = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$uninstallScript`""
        URLInfoAbout    = "https://github.com/$Repo"
        EstimatedSize   = $sizeKB
        NoModify        = 1
        NoRepair        = 1
    }
    foreach ($entry in $props.GetEnumerator()) {
        $type = if ($entry.Value -is [int]) { 'DWord' } else { 'String' }
        New-ItemProperty -Path $regPath -Name $entry.Key -Value $entry.Value -PropertyType $type -Force | Out-Null
    }
    Write-Ok "Registered 'xtool for Windows' ($Version) in Windows Installed Apps."
}

# --- Main ---

Write-Host ''
Write-Host 'xtool for Windows — Installer' -ForegroundColor White
Write-Host "Install directory: $InstallDir"
Write-Host ''

$missingPrereqs = @()
if (!$SkipPrereqs) {
    if (!(Test-HasSwift64)) { $missingPrereqs += 'Swift 6.4+ Toolchain (Swift.Toolchain)' }
    if (!(Test-HasMSVC)) { $missingPrereqs += 'Visual Studio C++ Build Tools' }
    if (!(Test-HasPosixShell)) { $missingPrereqs += 'Git for Windows (sh.exe)' }
    if (!(Test-HasAppleDeviceService)) { $missingPrereqs += 'Apple Devices (Apple Mobile Device Service)' }
    if ($CocoaPods -and !(Get-Command pod -ErrorAction SilentlyContinue)) { $missingPrereqs += 'Ruby 3.4 + CocoaPods' }
    if ($ReactNative -and !(Get-Command node -ErrorAction SilentlyContinue)) { $missingPrereqs += 'Node.js LTS' }
}

Write-Host 'Plan:'
if ($missingPrereqs.Count -gt 0) {
    Write-Host '  - Install missing prerequisites via winget:'
    foreach ($p in $missingPrereqs) { Write-Host "      * $p" }
} elseif (!$SkipPrereqs) {
    Write-Host '  - All required prerequisites are already installed.'
}
Write-Host '  - Ensure Windows Developer Mode and Long Paths are enabled'
Write-Host "  - Install xtool bundle into $InstallDir"
Write-Host '  - Register xtool in user PATH and Windows Installed Apps'
Write-Host ''

if (!$Yes -and [Environment]::UserInteractive) {
    $answer = Read-Host 'Proceed? [Y/n]'
    if ($answer -and $answer -notmatch '^(y|yes)$') {
        Write-Host 'Cancelled.'
        return
    }
}

if (!$SkipPrereqs) {
    if (!(Test-HasSwift64)) {
        Install-WingetPackage -Id 'Swift.Toolchain' -Label 'Swift Toolchain'
    } else { Write-Ok 'Swift 6.4+ found.' }

    if (!(Test-HasMSVC)) {
        Install-WingetPackage -Id 'Microsoft.VisualStudio.2022.BuildTools' -Label 'VS C++ Build Tools' -Override '--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended'
    } else { Write-Ok 'MSVC C++ Build Tools found.' }

    if (!(Test-HasPosixShell)) {
        Install-WingetPackage -Id 'Git.Git' -Label 'Git for Windows'
    } else { Write-Ok 'POSIX shell (sh.exe) found.' }

    if (!(Test-HasAppleDeviceService)) {
        Install-WingetPackage -Id '9NP83LWLPZ9K' -Label 'Apple Devices' -Source 'msstore'
    } else { Write-Ok 'Apple Mobile Device Service found.' }

    if ($ReactNative -and !(Get-Command node -ErrorAction SilentlyContinue)) {
        Install-WingetPackage -Id 'OpenJS.NodeJS.LTS' -Label 'Node.js LTS'
    }
    if ($CocoaPods -and !(Get-Command pod -ErrorAction SilentlyContinue)) {
        Install-WingetPackage -Id 'RubyInstallerTeam.RubyWithDevKit.3.4' -Label 'Ruby 3.4'
    }
}

Enable-WindowsDevSettings

$tempWork = Join-Path $env:TEMP ("xtool-install-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempWork -Force | Out-Null
try {
    $versionLabel = 'local'
    if ($Bundle) {
        $zipPath = (Resolve-Path -LiteralPath $Bundle).Path
        Write-Step "Using local bundle: $zipPath"
    } else {
        Write-Step "Resolving latest release from $Repo..."
        $release = Resolve-ReleaseAsset -Repo $Repo -Tag $Tag
        $versionLabel = $release.Tag
        $zipPath = Join-Path $tempWork 'xtool-windows-x64.zip'
        Write-Step "Downloading xtool-windows-x64.zip ($versionLabel)..."
        curl.exe --fail --location --progress-bar --output $zipPath $release.ZipUrl
        if ($LASTEXITCODE -ne 0) { throw "Failed to download $($release.ZipUrl)" }
        if ($release.ShaUrl) {
            $shaPath = Join-Path $tempWork 'xtool-windows-x64.zip.sha256'
            curl.exe --fail --location --silent --show-error --output $shaPath $release.ShaUrl
            if ($LASTEXITCODE -ne 0) { throw "Failed to download $($release.ShaUrl)" }
            $expected = ((Get-Content -LiteralPath $shaPath -Raw).Trim() -split '\s+')[0].ToLowerInvariant()
            $actual = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $expected) {
                throw "SHA-256 mismatch! Expected $expected, got $actual."
            }
            Write-Ok "Verified SHA-256 ($actual)."
        }
    }

    $extractDir = Join-Path $tempWork 'extract'
    Write-Step "Extracting to $InstallDir..."
    Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force
    $payload = Join-Path $extractDir 'xtool-windows-x64'
    if (!(Test-Path -LiteralPath $payload)) { $payload = $extractDir }

    if (Test-Path -LiteralPath $InstallDir) {
        Remove-Item -LiteralPath $InstallDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    Get-ChildItem -LiteralPath $payload -Force | Move-Item -Destination $InstallDir

    # Convenience alias `xtoolw` alongside `xtool.exe`.
    $binDir = Join-Path $InstallDir 'bin'
    '@echo off' + "`r`n" + '"%~dp0xtool.exe" %*' | Set-Content -LiteralPath (Join-Path $binDir 'xtoolw.cmd') -Encoding ascii

    if ($versionLabel -eq 'local' -and (Test-Path (Join-Path $InstallDir 'VERSION'))) {
        $versionLabel = (Get-Content (Join-Path $InstallDir 'VERSION') -Raw).Trim()
    }

    Add-ToUserPath $binDir
    Register-InstalledApp -InstallDir $InstallDir -Version $versionLabel -Repo $Repo

    if ($CocoaPods) {
        $shim = (Join-Path $InstallDir 'share\cocoapods\xtool_cocoapods_windows.rb') -replace '\\', '/'
        if (Test-Path $shim) {
            [Environment]::SetEnvironmentVariable('RUBYOPT', "-r$shim", 'User')
            Write-Ok "Configured RUBYOPT for CocoaPods Windows shim."
        }
    }

    Write-Host ''
    Write-Step 'Running xtool doctor...'
    & (Join-Path $binDir 'xtool.exe') doctor
    Write-Host ''
    Write-Host 'Installation complete!' -ForegroundColor Green
    Write-Host 'Open a new terminal and run `xtool setup` to sign in with your Apple ID and install the Darwin SDK from Xcode.xip.'
} finally {
    Remove-Item -LiteralPath $tempWork -Recurse -Force -ErrorAction SilentlyContinue
}
