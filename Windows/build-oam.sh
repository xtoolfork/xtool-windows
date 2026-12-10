#!/bin/sh
# Builds OpenAppleMacrosServer for Windows and packs it like the upstream Linux
# release assets (info.json + the server), for `xtool sdk` via XTL_OAM_TARBALL:
#
#   Windows/build-oam.sh [path/to/OpenAppleMacros]
#   XTL_OAM_TARBALL="$PWD/out/OpenAppleMacrosServer-windows-x86_64.tar.gz" xtool sdk install ...
#
# The checkout must be at the tag SDKBuilder.oamVersion names. Upstream needs no
# source change for Windows; only a release job (see PORTING.md).
set -eu

here=$(cd "$(dirname "$0")" && pwd)
oam=${1:-"$here/../../OpenAppleMacros"}
oam=$(cd "$oam" && pwd)
want=$(sed -n 's/.*static let oamVersion = "\(.*\)".*/\1/p' "$here/../Sources/XToolSupport/SDKBuilder.swift")
have=$(git -C "$oam" describe --tags --exact-match 2>/dev/null || echo "?")
if [ "v$want" != "$have" ]; then
    echo "OpenAppleMacros checkout is at '$have', xtool wants v$want" >&2
    exit 1
fi

. "$here/env.sh"
(cd "$oam" && swift build -c release --product OpenAppleMacrosServer $XTOOL_WIN_FLAGS)

stage="$here/out/oam-stage"
rm -rf "$stage"
mkdir -p "$stage"
cp "$oam/.build/out/Products/Release-windows-x86_64/OpenAppleMacrosServer.exe" "$stage/"

# same as upstream's `make build-info`: every Sources/*Macros module is a plugin
plugins=$(cd "$oam/Sources" && ls -d *Macros | sort | sed 's/.*/"&"/' | paste -sd, -)
printf '{"plugins":[%s]}\n' "$plugins" > "$stage/info.json"

out="$here/out/OpenAppleMacrosServer-windows-x86_64.tar.gz"
# the system bsdtar: Git's GNU tar takes `C:` for a host name
(cd "$stage" && "$SYSTEMROOT/System32/tar.exe" czf "$(cygpath -w "$out")" info.json OpenAppleMacrosServer.exe)
rm -rf "$stage"
echo "$out"
