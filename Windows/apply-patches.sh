#!/bin/bash
# Recreate the patched dependencies in ./Packages (swift package edit) from
# Windows/patches. Run from the xtool root in Git Bash, after `swift package resolve`.
set -euo pipefail
cd "$(dirname "$0")/.."
for patch in Windows/patches/*.patch; do
    name="$(basename "$patch" .patch)"
    if [[ ! -d "Packages/$name" ]]; then
        swift package edit "$name"
    fi
    git -C "Packages/$name" apply --whitespace=nowarn "$PWD/$patch"
    echo "patched $name"
done
