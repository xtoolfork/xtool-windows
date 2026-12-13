[CmdletBinding()]
param([string]$Source = (Join-Path $PSScriptRoot '../../OpenAppleMacros'))
$ErrorActionPreference = 'Stop'
$Source = (Resolve-Path -LiteralPath $Source).Path
$builder = Get-Content (Join-Path $PSScriptRoot '../Sources/XToolSupport/SDKBuilder.swift') -Raw
if ($builder -notmatch 'static let oamVersion = "([^"]+)"') { throw 'Missing OpenAppleMacros version' }
$tag = "v$($Matches[1])"
$current = git -C $Source describe --tags --exact-match HEAD
if ($LASTEXITCODE -or $current -ne $tag) { throw "OpenAppleMacros must be at $tag" }
. (Join-Path $PSScriptRoot 'bootstrap.ps1')
Push-Location $Source
try {
    swift build -c release --product OpenAppleMacrosServer @XToolWinFlags
    if ($LASTEXITCODE) { throw 'OpenAppleMacrosServer build failed' }
    $out = Join-Path $PSScriptRoot 'out'
    $stage = New-Item -ItemType Directory -Force (Join-Path $out "oam-$([guid]::NewGuid())")
    Copy-Item '.build/out/Products/Release-windows-x86_64/OpenAppleMacrosServer.exe' $stage.FullName
    $plugins = @(Get-ChildItem Sources -Directory -Filter '*Macros' | Sort-Object Name | Select-Object -ExpandProperty Name)
    if (!$plugins.Count) { throw 'No macro plugins found' }
    @{plugins=$plugins} | ConvertTo-Json | Set-Content "$($stage.FullName)/info.json" -Encoding ascii
    & "$env:SystemRoot/System32/tar.exe" czf "$out/OpenAppleMacrosServer-windows-x86_64.tar.gz" -C $stage.FullName info.json OpenAppleMacrosServer.exe
    if ($LASTEXITCODE) { throw 'Macro archive failed' }
    Remove-Item -LiteralPath "$($stage.FullName)/info.json","$($stage.FullName)/OpenAppleMacrosServer.exe"
    [IO.Directory]::Delete($stage.FullName)
} finally { Pop-Location }
