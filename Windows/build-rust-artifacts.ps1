[CmdletBinding()]
param([string]$IDeviceRoot)
$ErrorActionPreference = 'Stop'
if (!$IDeviceRoot) { $IDeviceRoot = Join-Path $PSScriptRoot '../../swift-idevice' }
. (Join-Path $PSScriptRoot 'bootstrap.ps1')
if ($env:XTOOL_RCODESIGN_LOCAL -ne '1') {
    & (Join-Path $PSScriptRoot 'build-rcodesign.ps1')
}
$triple = 'x86_64-pc-windows-msvc'
$swiftTriple = 'x86_64-unknown-windows-msvc'
$IDeviceRoot = (Resolve-Path $IDeviceRoot).Path
Push-Location $IDeviceRoot
try {
    rustup target add $triple
    if ($LASTEXITCODE) { throw 'rustup target add failed' }
    cargo build --locked --release --target $triple
    if ($LASTEXITCODE) { throw 'swift-idevice Rust build failed' }
    $bundle = "out/CIdeviceBinary.artifactbundle"
    New-Item -ItemType Directory -Force "$bundle/$swiftTriple","$bundle/include" | Out-Null
    Copy-Item "target/$triple/release/swift_idevice.dll" "$bundle/$swiftTriple/" -Force
    Copy-Item "target/$triple/release/swift_idevice.dll.lib" "$bundle/$swiftTriple/swift_idevice.lib" -Force
    Copy-Item include/swift_idevice.h,include/module.modulemap "$bundle/include" -Force
    @{
        schemaVersion = '1.0'
        artifacts = @{ CIdeviceBinary = @{
            version = '0.1.0'; type = 'staticLibrary'
            variants = @(@{
                path = "$swiftTriple/swift_idevice.lib"
                supportedTriples = @($swiftTriple)
                staticLibraryMetadata = @{headerPaths = @('include'); moduleMapPath = 'include/module.modulemap'}
            })
        }}
    } | ConvertTo-Json -Depth 8 | Set-Content "$bundle/info.json" -Encoding ascii
} finally { Pop-Location }

$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
foreach ($source in @(
    (Join-Path $PSScriptRoot '../Packages/swift-rcodesign/out/RCodesignBinary.artifactbundle'),
    (Join-Path $IDeviceRoot 'out/CIdeviceBinary.artifactbundle')
)) {
    $archive = Join-Path $out ((Split-Path $source -Leaf) -replace '\.artifactbundle$', '-windows-x64.artifactbundle.zip')
    Compress-Archive -Path $source -DestinationPath $archive -CompressionLevel Optimal -Force
    $hash = (Get-FileHash $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $(Split-Path $archive -Leaf)" | Set-Content "$archive.sha256" -Encoding ascii
    Write-Output "$archive ($hash)"
}

$sourceArchive = Join-Path $out 'swift-idevice-source.zip'
git -C $IDeviceRoot archive --format=zip "--output=$sourceArchive" HEAD Package.swift Sources LICENSE
if ($LASTEXITCODE) { throw 'Unable to create the swift-idevice Swift source archive' }
$hash = (Get-FileHash $sourceArchive -Algorithm SHA256).Hash.ToLowerInvariant()
"$hash  swift-idevice-source.zip" | Set-Content "$sourceArchive.sha256" -Encoding ascii

