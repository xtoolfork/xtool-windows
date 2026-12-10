#!/bin/bash
# Build swift-rcodesign's Rust library for Windows into the artifactbundle that
# Packages/swift-rcodesign/Package.swift points at on Windows (out/ is gitignored).
set -euo pipefail
cd "$(dirname "$0")/../Packages/swift-rcodesign"
cargo build --locked --release --target x86_64-pc-windows-msvc
registry="$(cygpath -m "$HOME/.cargo/registry/src")"
win48="$(ls -d "$registry"/*/windows_x86_64_msvc-0.48.*/lib/windows.0.48.5.lib | head -1)"
win52="$(ls -d "$registry"/*/windows_x86_64_msvc-0.52.*/lib/windows.0.52.0.lib | head -1)"
bundle=out/RCodesignBinary.artifactbundle
mkdir -p "$bundle/x86_64-unknown-windows-msvc" "$bundle/include"
# One archive: the Rust staticlib plus the windows-targets import libraries it refers to.
MSYS2_ARG_CONV_EXCL='*' lld-link /lib "/out:$bundle/x86_64-unknown-windows-msvc/rcodesign_ffi.lib" \
    target/x86_64-pc-windows-msvc/release/rcodesign_ffi.lib "$win48" "$win52"
cp include/rcodesign.h include/module.modulemap "$bundle/include/"
cat > "$bundle/info.json" <<'JSON'
{
    "schemaVersion": "1.0",
    "artifacts": {
        "RCodesignBinary": {
            "version": "0.2.0",
            "type": "staticLibrary",
            "variants": [
                {
                    "path": "x86_64-unknown-windows-msvc/rcodesign_ffi.lib",
                    "supportedTriples": ["x86_64-unknown-windows-msvc"],
                    "staticLibraryMetadata": {
                        "headerPaths": ["include"],
                        "moduleMapPath": "include/module.modulemap"
                    }
                }
            ]
        }
    }
}
JSON
echo "built $bundle"
