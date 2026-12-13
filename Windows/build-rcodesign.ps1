[CmdletBinding()]
param([switch]$Force)
$ErrorActionPreference = 'Stop'
$checkout = Join-Path $PSScriptRoot '../Packages/swift-rcodesign'
if (!(Test-Path -LiteralPath "$checkout/Cargo.toml")) {
    throw 'Local Rust builds require the swift-rcodesign checkout in Packages. Run swift package edit swift-rcodesign first.'
}
Push-Location $checkout
try {
    $bundle = Join-Path (Get-Location).Path 'out/RCodesignBinary.artifactbundle'
    $library = Join-Path $bundle 'x86_64-unknown-windows-msvc/rcodesign_ffi.lib'
    if (!$Force -and (Test-Path $library) -and (Test-Path "$bundle/info.json")) { return }
    rustup target add x86_64-pc-windows-msvc
    if ($LASTEXITCODE) { throw 'rustup target add failed' }
    cargo build --locked --release --target x86_64-pc-windows-msvc
    if ($LASTEXITCODE) { throw 'rcodesign Rust build failed' }

    $cargoRoot = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
    $registry = Join-Path $cargoRoot 'registry/src'
    $win48 = Get-ChildItem "$registry/*/windows_x86_64_msvc-0.48.5/lib/windows.0.48.5.lib" | Select-Object -First 1
    $win52 = Get-ChildItem "$registry/*/windows_x86_64_msvc-0.52.6/lib/windows.0.52.0.lib" | Select-Object -First 1
    if (!$win48 -or !$win52) { throw 'Cargo Windows import libraries are missing' }
    New-Item -ItemType Directory -Force (Split-Path $library), "$bundle/include" | Out-Null
    lld-link /lib "/out:$library" target/x86_64-pc-windows-msvc/release/rcodesign_ffi.lib $win48.FullName $win52.FullName
    if ($LASTEXITCODE) { throw 'Unable to combine rcodesign static and import libraries' }
    Copy-Item include/rcodesign.h,include/module.modulemap "$bundle/include" -Force
    @{
        schemaVersion = '1.0'
        artifacts = @{ RCodesignBinary = @{
            version = '0.2.0'; type = 'staticLibrary'
            variants = @(@{
                path = 'x86_64-unknown-windows-msvc/rcodesign_ffi.lib'
                supportedTriples = @('x86_64-unknown-windows-msvc')
                staticLibraryMetadata = @{headerPaths = @('include'); moduleMapPath = 'include/module.modulemap'}
            })
        }}
    } | ConvertTo-Json -Depth 8 | Set-Content "$bundle/info.json" -Encoding ascii
} finally { Pop-Location }
