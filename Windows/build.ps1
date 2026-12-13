[CmdletBinding()]
param([switch]$Release)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'bootstrap.ps1')
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    if ($Release) {
        swift build -c release @XToolWinFlags
    } else {
        swift build --build-tests @XToolWinFlags
    }
    if ($LASTEXITCODE) { throw 'Swift build failed' }
    if (!$Release) {
        $extraPaths = @()
        $swiftRoot = Join-Path $env:LOCALAPPDATA 'Programs\Swift'
        $extraPaths += Get-ChildItem (Join-Path $swiftRoot 'Runtimes\*\usr\bin') -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName
        $extraPaths += Get-ChildItem (Join-Path $swiftRoot 'Platforms\*\Windows.platform\Developer\Library\Testing-*\usr\bin64') -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName
        $extraPaths += Get-ChildItem (Join-Path $swiftRoot 'Platforms\*\Windows.platform\Developer\Library\XCTest-*\usr\bin64') -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName
        $ideviceDll = Get-ChildItem '.build/artifacts' -Recurse -Filter 'swift_idevice.dll' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($ideviceDll) { $extraPaths += $ideviceDll.DirectoryName }
        if ($extraPaths.Count -gt 0) {
            $env:PATH = ($extraPaths -join ';') + ';' + $env:PATH
        }
        & '.build/out/Products/Debug-windows-x86_64/XToolTests-test-runner.exe' --testing-library swift-testing
        if ($LASTEXITCODE) { throw 'XTool tests failed' }
    }
} finally { Pop-Location }
