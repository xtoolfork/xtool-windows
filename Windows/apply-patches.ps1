[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
Push-Location $repo
try {
    $patches = Get-ChildItem (Join-Path $PSScriptRoot 'patches/*.patch')
    if (($patches | Where-Object { !(Test-Path "Packages/$($_.BaseName)/.git") }) -and
        !(Test-Path 'Packages/swift-rcodesign/.git')) {
        swift package resolve
        if ($LASTEXITCODE) { throw 'swift package resolve failed' }
    }
    foreach ($patch in $patches) {
        $name = $patch.BaseName
        $checkout = Join-Path $repo "Packages/$name"
        if (!(Test-Path $checkout)) {
            swift package edit $name
            if ($LASTEXITCODE) { throw "Unable to edit $name" }
        }
        try {
            $ErrorActionPreference = 'Continue'
            git -C $checkout apply --reverse --check --ignore-space-change --whitespace=nowarn $patch.FullName 2>$null
        } finally { $ErrorActionPreference = 'Stop' }
        if (!$LASTEXITCODE) { continue }
        git -C $checkout apply --ignore-space-change --whitespace=nowarn $patch.FullName
        if ($LASTEXITCODE) { throw "Unable to patch $name" }
    }
} finally { Pop-Location }

