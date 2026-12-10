#!/bin/sh
# Builds the SDK toolset for Windows from the same LLVM as upstream's
# darwin-tools-linux-llvm release that SDKBuilder.darwinToolsVersion names, and
# packs it like that release (bin/…), for `xtool sdk` via XTL_TOOLSET_TARBALL:
#
#   Windows/build-darwin-tools.sh [path/to/llvm-project]
#   XTL_TOOLSET_TARBALL="$PWD/Windows/out/toolset-windows-x86_64.tar.gz" xtool sdk build ...
#
# The checkout must be xtool-org/llvm-project at $llvm_commit (a shallow fetch is
# enough). The Windows Swift toolchain's own lld can't link for iOS and doesn't
# read Xcode 27's TBDs; this LLVM can. Needs Visual Studio (Build Tools) with
# the C++ workload, ~10 GB of disk, and an hour or two.
#
# Differences from upstream's build.sh, all Windows mechanics: MSVC instead of a
# static Linux build; separate executables instead of the multicall `llvm`
# driver, since the toolset can't rely on symlinks (Developer Mode) and Windows
# has no `#!` wrapper; so `ld64.lld.exe` is lld (it picks its flavor from its
# name), `lipo.exe` is llvm-lipo and `llvm-lib.exe` is llvm-libtool-darwin, the
# Apple-flavored librarian swift-build expects under that name.
set -eu

# darwin-tools-linux-llvm v1.2.0 and v1.3.0 both pin this commit.
llvm_commit=97e187f63532c453a8c785c9eb0d29ab7bb85f7c

here=$(cd "$(dirname "$0")" && pwd)
llvm=${1:-"$here/../../darwin-tools-llvm/llvm-project"}
llvm=$(cd "$llvm" && pwd)
have=$(git -C "$llvm" rev-parse HEAD)
if [ "$have" != "$llvm_commit" ]; then
    echo "llvm-project checkout is at $have, want $llvm_commit" >&2
    exit 1
fi

build=${XTL_DARWIN_TOOLS_BUILD:-"$(dirname "$llvm")/build"}
jobs=${XTL_DARWIN_TOOLS_JOBS:-$(nproc)}
mkdir -p "$build"

vs=$("${ProgramFiles:-C:/Program Files} (x86)/Microsoft Visual Studio/Installer/vswhere.exe" \
    -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 \
    -property installationPath | tr -d '\r')
[ -n "$vs" ] || { echo "Visual Studio with the C++ tools not found" >&2; exit 1; }
cmake_dir="$vs/Common7/IDE/CommonExtensions/Microsoft/CMake"

tools="lld dsymutil llvm-libtool-darwin llvm-lipo llvm-objcopy"
script="$build/build.bat"
cat > "$script" <<EOF
@echo off
call "$(cygpath -w "$vs")\\VC\\Auxiliary\\Build\\vcvars64.bat" >nul || exit /b 1
set "PATH=$(cygpath -w "$cmake_dir/CMake/bin");$(cygpath -w "$cmake_dir/Ninja");%PATH%"
cmake -B "$(cygpath -w "$build/cmake")" -S "$(cygpath -w "$llvm/llvm")" -G Ninja ^
    -DCMAKE_BUILD_TYPE=Release ^
    -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded ^
    -DLLVM_INCLUDE_TESTS=OFF ^
    -DLLVM_INCLUDE_BENCHMARKS=OFF ^
    -DLLVM_INCLUDE_EXAMPLES=OFF ^
    -DLLVM_TARGETS_TO_BUILD="AArch64;X86" ^
    -DLLVM_ENABLE_PROJECTS=lld ^
    -DLLVM_ENABLE_ZLIB=OFF ^
    -DLLVM_ENABLE_ZSTD=OFF ^
    -DLLVM_ENABLE_LIBXML2=OFF ^
    -DLLVM_ENABLE_DIA_SDK=OFF ^
    -DLLVM_PARALLEL_LINK_JOBS=1 || exit /b 1
cmake --build "$(cygpath -w "$build/cmake")" -j $jobs -t $tools || exit /b 1
EOF
cmd //c "$(cygpath -w "$script")"

bin="$build/cmake/bin"
stage="$build/stage"
rm -rf "$stage"
mkdir -p "$stage/bin"
cp "$bin/lld.exe" "$stage/bin/ld64.lld.exe"
cp "$bin/dsymutil.exe" "$stage/bin/dsymutil.exe"
cp "$bin/llvm-lipo.exe" "$stage/bin/lipo.exe"
cp "$bin/llvm-objcopy.exe" "$stage/bin/llvm-objcopy.exe"
cp "$bin/llvm-libtool-darwin.exe" "$stage/bin/llvm-lib.exe"

mkdir -p "$here/out"
out="$here/out/toolset-windows-x86_64.tar.gz"
# the system bsdtar: Git's GNU tar takes `C:` for a host name
(cd "$stage" && "$SYSTEMROOT/System32/tar.exe" czf "$(cygpath -w "$out")" bin)
echo "$out"
