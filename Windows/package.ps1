[CmdletBinding()]
param(
    [string]$Output,
    [string]$Assets,
    [string]$ResourceTools
)
$ErrorActionPreference = 'Stop'
if (!$Output) { $Output = Join-Path $PSScriptRoot 'out/dist' }
if (!$Assets) { $Assets = Join-Path $PSScriptRoot 'out' }
$repo = Split-Path $PSScriptRoot -Parent
$products = Join-Path $repo '.build/out/Products/Release-windows-x86_64'
$readobj = (Get-Command llvm-readobj.exe).Source
$search = @($products, $env:XTOOL_SWIFT_RUNTIME, (Join-Path $env:VCPKG_ROOT 'installed/x64-windows/bin'))
$ideviceArtifact = Get-ChildItem (Join-Path $repo '.build/artifacts') -Recurse -Filter 'swift_idevice.dll' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($ideviceArtifact) { $search += $ideviceArtifact.DirectoryName }
if ($env:VCToolsRedistDir) {
    $search += (Get-ChildItem (Join-Path $env:VCToolsRedistDir 'x64') -Directory -Filter 'Microsoft.VC*.CRT').FullName
}
foreach ($asset in 'toolset-windows-x86_64.tar.gz','OpenAppleMacrosServer-windows-x86_64.tar.gz') {
    if (!(Test-Path (Join-Path $Assets $asset))) { throw "Missing release input $asset" }
}
$name = 'xtool-windows-x64'
New-Item -ItemType Directory -Force $Output | Out-Null
$work = New-Item -ItemType Directory (Join-Path (Resolve-Path $Output) ("stage-" + [guid]::NewGuid()))
try {
    $stage = Join-Path $work.FullName $name
    $bin = Join-Path $stage 'bin'
    $share = Join-Path $stage 'share/xtool'
    New-Item -ItemType Directory -Force $bin,$share | Out-Null
    $queue = [Collections.Generic.Queue[string]]::new()
    foreach ($exe in 'xtool.exe','xtool-emulate-tool.exe') { $queue.Enqueue((Join-Path $products $exe)) }
    $idevice = Join-Path $products 'swift_idevice.dll'
    if (Test-Path $idevice) { $queue.Enqueue($idevice) }
    $seen = @{}
    while ($queue.Count) {
        $file = $queue.Dequeue()
        $leaf = Split-Path $file -Leaf
        if ($seen.ContainsKey($leaf)) { continue }
        $seen[$leaf] = $true
        Copy-Item -LiteralPath $file -Destination $bin
        $imports = & $readobj --coff-imports $file
        if ($LASTEXITCODE) { throw "Cannot inspect $leaf" }
        foreach ($line in $imports) {
            if ($line -notmatch '^\s*Name:\s*(.+\.dll)\s*$') { continue }
            $dll = $Matches[1]
            if ($seen.ContainsKey($dll)) { continue }
            $hit = $search | Where-Object { $_ -and (Test-Path (Join-Path $_ $dll)) } | Select-Object -First 1
            if ($hit) { $queue.Enqueue((Join-Path $hit $dll)) }
            elseif ($dll -notmatch '^(api-ms-|ext-ms-)' -and !(Test-Path (Join-Path "$env:SystemRoot/System32" $dll))) {
                throw "Unresolved DLL $dll imported by $leaf"
            }
        }
    }
    Get-ChildItem $products | Where-Object { $_.Extension -in '.bundle','.resources' } |
        Copy-Item -Destination $bin -Recurse
    foreach ($asset in 'toolset-windows-x86_64.tar.gz','OpenAppleMacrosServer-windows-x86_64.tar.gz') {
        Copy-Item -LiteralPath (Join-Path $Assets $asset) -Destination $share
    }
    if ($ResourceTools) {
        $unpacked = New-Item -ItemType Directory (Join-Path $work.FullName 'toolset')
        $tarball = Join-Path $share 'toolset-windows-x86_64.tar.gz'
        tar.exe -xzf $tarball -C $unpacked.FullName
        if ($LASTEXITCODE) { throw 'Failed to unpack the toolset' }
        foreach ($tool in 'actool','ibtool','momc','mapc','xcstringstool') {
            Copy-Item -LiteralPath $ResourceTools -Destination (Join-Path $unpacked.FullName "bin/$tool.exe") -Force
        }
        $rtLicense = Join-Path (Split-Path (Split-Path (Split-Path $ResourceTools -Parent) -Parent) -Parent) 'LICENSE-sweetpad.md'
        if (Test-Path -LiteralPath $rtLicense) {
            Copy-Item -LiteralPath $rtLicense -Destination $share -Force
        }
        tar.exe -czf $tarball -C $unpacked.FullName .
        if ($LASTEXITCODE) { throw 'Failed to repack the toolset' }
    }
    Copy-Item (Join-Path $PSScriptRoot 'cocoapods') (Join-Path $stage 'share') -Recurse
    git -C $repo describe --tags --always --dirty | Set-Content (Join-Path $stage 'VERSION') -Encoding ascii
    $thirdParty = @(
        '# Third-party components',
        'Swift runtime and Foundation (Apache-2.0 with Runtime Library Exception)',
        'Microsoft Visual C++ redistributable',
        'vcpkg libraries: libimobiledevice, libusbmuxd, libplist, OpenSSL, liblzma and zlib'
    )
    if ($ResourceTools) {
        $thirdParty += 'actool/ibtool/momc/mapc/xcstringstool: SweetPad reimplementations (MIT OR Apache-2.0), see share/xtool/LICENSE-sweetpad.md'
    }
    $thirdParty | Set-Content (Join-Path $stage 'THIRD-PARTY.md') -Encoding ascii
    $pathBeforeSmoke = $env:Path
    try {
        $env:Path = "$env:SystemRoot/System32;$env:SystemRoot"
        & (Join-Path $bin 'xtool.exe') --version
        if ($LASTEXITCODE) { throw 'Packaged xtool cannot start' }
        $env:Path = $pathBeforeSmoke
        & (Join-Path $bin 'xtool.exe') doctor
        # doctor reports missing iOS development prerequisites on a clean runner.
        if ($LASTEXITCODE -notin 0,1) { throw "Packaged doctor failed to run: $LASTEXITCODE" }
    } finally { $env:Path = $pathBeforeSmoke }
    $zip = Join-Path (Resolve-Path $Output) "$name.zip"
    Compress-Archive -Path $stage -DestinationPath $zip -CompressionLevel Optimal -Force
    $sha = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    "$sha  $name.zip" | Set-Content "$zip.sha256" -Encoding ascii
} finally {
    $resolved = (Resolve-Path -LiteralPath $work.FullName).Path
    if ($resolved.StartsWith((Resolve-Path $Output).Path + '\', [StringComparison]::OrdinalIgnoreCase)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}

