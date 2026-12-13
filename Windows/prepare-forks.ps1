[CmdletBinding()]
param([string]$Destination, [string]$Owner = 'unkwnunkw0')
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
if (!$Destination) { $Destination = Join-Path (Split-Path $repo -Parent) 'xtool-forks' }
$Destination = (New-Item -ItemType Directory -Force $Destination).FullName
function Run-Git {
    & git @args
    if ($LASTEXITCODE) { throw ('git failed: ' + ($args -join ' ')) }
}
$pins = (Run-Git -C $repo show HEAD:Package.resolved | Out-String | ConvertFrom-Json).pins
$report = foreach ($patch in Get-ChildItem (Join-Path $PSScriptRoot 'patches/*.patch')) {
    $pin = $pins | Where-Object identity -eq $patch.BaseName | Select-Object -First 1
    if (!$pin.state.revision) { throw "Missing locked revision for $($patch.BaseName)" }
    $name = ($pin.location.TrimEnd('/') -split '/')[-1] -replace '\.git$', ''
    $checkout = Join-Path $Destination $name
    $forkUrl = "https://github.com/$Owner/$name.git"
    if (!(Test-Path $checkout)) {
        $cached = Join-Path $repo "Packages/$($patch.BaseName)"
        $source = if (Test-Path (Join-Path $cached '.git')) { $cached } else { $pin.location }
        Run-Git clone --quiet --no-checkout --no-hardlinks $source $checkout
        Run-Git -C $checkout remote set-url origin $pin.location
        Run-Git -C $checkout remote add fork $forkUrl
        Run-Git -C $checkout switch -c windows $pin.state.revision
    }
    $current = Run-Git -C $checkout rev-parse HEAD
    if ($current -eq $pin.state.revision) {
        if (Run-Git -C $checkout status --porcelain) { throw "Unexpected changes in $checkout" }
        Run-Git -C $checkout apply --index --ignore-space-change --whitespace=nowarn $patch.FullName
        Run-Git -C $checkout -c "user.name=$Owner" -c "user.email=$Owner@users.noreply.github.com" commit --quiet -m "$($pin.identity): support Windows builds"
    } else {
        $parent = Run-Git -C $checkout rev-parse HEAD^
        if ($parent -ne $pin.state.revision) { throw "Unexpected history in $checkout" }
        Run-Git -C $checkout apply --reverse --check --ignore-space-change --whitespace=nowarn $patch.FullName
    }
    $revision = Run-Git -C $checkout rev-parse HEAD
    [pscustomobject]@{
        name = $name
        original = $pin.location
        base = $pin.state.revision
        revision = $revision
        push = "git -C `"$checkout`" push -u fork windows"
        dependency = ".package(url: `"$forkUrl`", revision: `"$revision`"),"
    }
}
$report | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $Destination 'publication.json') -Encoding UTF8
$report | Format-Table name,revision
