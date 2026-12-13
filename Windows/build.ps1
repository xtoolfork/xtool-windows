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
        & '.build/out/Products/Debug-windows-x86_64/XToolTests-test-runner.exe' --testing-library swift-testing
        if ($LASTEXITCODE) { throw 'XTool tests failed' }
    }
} finally { Pop-Location }
