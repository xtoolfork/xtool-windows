#!/bin/bash
# Collects a self-contained xtool for Windows into a zip: xtool.exe with every DLL it loads that isn't
# part of Windows (Swift runtime, Foundation, vcpkg's libimobiledevice & co., swift_idevice), the
# resource compilers (actool/ibtool/momc) and the CocoaPods shim. Run from Git Bash after a release
# build (`. Windows/env.sh; swift build -c release --product xtool $XTOOL_WIN_FLAGS`).
#
#   Windows/package.sh [--out DIR] [--resource-tools PATH/actool.exe] [--no-zip]
#
# Layout:  xtool-windows-x64/
#            bin/        xtool.exe, xtool-emulate-tool.exe, DLLs
#            share/xtool/ toolset (ld64.lld, lipo, ..., actool/ibtool/momc) and macros server tarballs
#            share/cocoapods/
#            VERSION, THIRD-PARTY.md
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
products="$root/.build/out/Products/Release-windows-x86_64"
out="$root/Windows/out/dist"
resource_tool="${XTOOL_RESOURCE_TOOL:-$HOME/projects/research/resource-tools/target/release/actool.exe}"
zip=1
while [ $# -gt 0 ]; do
  case "$1" in
    --out) out=$2; shift 2 ;;
    --resource-tools) resource_tool=$2; shift 2 ;;
    --no-zip) zip=0; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

readobj=$(command -v llvm-readobj) || { echo "llvm-readobj not found (Swift toolchain on PATH?)" >&2; exit 1; }
[ -f "$products/xtool.exe" ] || { echo "no release build at $products" >&2; exit 1; }

# Where non-system DLLs come from, in order. The Swift runtime the build linked against comes from
# the toolchain's Runtimes directory (same version as swiftc).
swiftc_dir=$(dirname "$(command -v swiftc)")
runtime_dir=$(ls -d "$swiftc_dir"/../../../../Runtimes/*/usr/bin 2>/dev/null | head -1)
vcpkg_bin="${VCPKG_ROOT:-$HOME/projects/vcpkg}/installed/x64-windows/bin"
search=("$products" "$runtime_dir" "$vcpkg_bin")
for d in "${search[@]}"; do [ -d "$d" ] || { echo "missing search directory: $d" >&2; exit 1; }; done

name=xtool-windows-x64
stage="$out/$name"
rm -rf "$stage"
mkdir -p "$stage/bin" "$stage/toolset" "$stage/share"

find_dll() { # name -> path, or nothing for system DLLs
  local d
  for d in "${search[@]}"; do
    local hit
    hit=$(find "$d" -maxdepth 1 -iname "$1" -print -quit)
    if [ -n "$hit" ]; then echo "$hit"; return; fi
  done
}

declare -A seen=()
queue=("$products/xtool.exe" "$products/xtool-emulate-tool.exe")
# loaded at runtime (LoadLibrary) rather than imported: iOS 17+ services
[ -f "$products/swift_idevice.dll" ] && queue+=("$products/swift_idevice.dll")
while [ ${#queue[@]} -gt 0 ]; do
  file=${queue[0]}; queue=("${queue[@]:1}")
  base=$(basename "$file")
  key=${base,,}
  [ -n "${seen[$key]:-}" ] && continue
  seen[$key]=1
  cp "$file" "$stage/bin/"
  while read -r dep; do
    [ -n "${seen[${dep,,}]:-}" ] && continue
    path=$(find_dll "$dep")
    [ -n "$path" ] && queue+=("$path")
  done < <("$readobj" --coff-imports --coff-load-config "$file" 2>/dev/null \
            | sed -n 's/^ *Name: \(.*\.[dD][lL][lL]\)$/\1/p' | sort -u)
done

# SwiftPM resource bundles (swift-build's platform specs, ...): found next to the executable at run time.
shopt -s nullglob
for bundle in "$products"/*.bundle "$products"/*.resources; do
  cp -r "$bundle" "$stage/bin/"
done
shopt -u nullglob

# The MSVC runtime the Swift runtime uses: Windows doesn't ship it (VC++ redistributable).
for crt in vcruntime140.dll vcruntime140_1.dll msvcp140.dll; do
  [ -f "$stage/bin/$crt" ] || { p=$(find_dll "$crt"); [ -n "$p" ] && cp "$p" "$stage/bin/"; }
done

# The SDK's toolset and macros server: not published upstream for Windows, so they ship here and
# `xtool sdk install` takes them from share/xtool (SDKBuilder.bundledTarball). The toolset gets the
# resource compilers (one binary dispatched by its name) added.
toolset_tgz="$root/Windows/out/toolset-windows-x86_64.tar.gz"
oam_tgz="$root/Windows/out/OpenAppleMacrosServer-windows-x86_64.tar.gz"
for f in "$toolset_tgz" "$oam_tgz"; do
  [ -f "$f" ] || { echo "missing $f (Windows/build-darwin-tools.sh, Windows/build-oam.sh)" >&2; exit 1; }
done
mkdir -p "$stage/share/xtool"
cp "$oam_tgz" "$stage/share/xtool/"
tmp=$(mktemp -d)
tar xzf "$toolset_tgz" -C "$tmp"
if [ -f "$resource_tool" ]; then
  for t in actool ibtool momc mapc xcstringstool; do cp "$resource_tool" "$tmp/bin/$t.exe"; done
  rt_root=$(cd "$(dirname "$resource_tool")/../.." && pwd)
  [ -f "$rt_root/LICENSE-sweetpad.md" ] && cp "$rt_root/LICENSE-sweetpad.md" "$stage/share/xtool/"
else
  echo "warning: no resource compilers at $resource_tool (asset catalogs, storyboards, Core Data need them)" >&2
fi
(cd "$tmp" && tar czf "$stage/share/xtool/$(basename "$toolset_tgz")" .)
rm -rf "$tmp"
rmdir "$stage/toolset"

cp -r "$root/Windows/cocoapods" "$stage/share/cocoapods"

version=$(git -C "$root" describe --tags --always --dirty 2>/dev/null || echo unknown)
echo "$version" > "$stage/VERSION"
{
  echo "# Third-party components in this bundle"
  echo
  echo "- Swift runtime and Foundation (Apache-2.0 with Runtime Library Exception), from the Swift toolchain"
  echo "- Microsoft Visual C++ runtime (redistributable)"
  echo "- libimobiledevice, libusbmuxd, libplist (LGPL-2.1), OpenSSL (Apache-2.0), liblzma, zlib: vcpkg builds"
  echo "- actool/ibtool/momc/mapc/xcstringstool: SweetPad reimplementations (MIT OR Apache-2.0), see share/xtool/LICENSE-sweetpad.md"
} > "$stage/THIRD-PARTY.md"

echo "bundle: $stage"
ls "$stage/bin" | sed 's/^/  /'
du -sh "$stage" | cut -f1 | sed 's/^/size: /'

if [ $zip = 1 ]; then
  rm -f "$out/$name.zip"
  (cd "$out" && powershell.exe -NoProfile -NonInteractive -Command \
    "Compress-Archive -Path '$name' -DestinationPath '$name.zip' -CompressionLevel Optimal")
  (cd "$out" && sha256sum "$name.zip" > "$name.zip.sha256")
  echo "zip: $out/$name.zip ($(du -h "$out/$name.zip" | cut -f1))"
  cat "$out/$name.zip.sha256"
fi
