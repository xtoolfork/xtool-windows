# Source before `swift build` on Windows: vcpkg's C libraries via pkg-config.
_xtool_projects="${XTOOL_PROJECTS_DIR:-$HOME/projects}"
export PATH="${XTOOL_WIN_TOOLS:-$_xtool_projects/xtool-win-tools}:${VCPKG_ROOT:-$_xtool_projects/vcpkg}/installed/x64-windows/bin:$PATH"
export PKG_CONFIG_PATH="$(cygpath -m "${VCPKG_ROOT:-$_xtool_projects/vcpkg}/installed/x64-windows/lib/pkgconfig")"
# Swift 6.4.3's clang 21 vs the MSVC 14.52 STL, which wants clang 22.
XTOOL_WIN_FLAGS="-Xcc -D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH -Xcxx -D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH"
# swift-nio-extras links zlib as `zlib.lib` on Windows; vcpkg names it `libz.lib` (same DLL, libz.dll).
# A copy under that name in xtool-win-tools/lib, added to the link search path.
# (Not LIB: setting it stops lld-link from finding the MSVC libraries itself.)
XTOOL_WIN_FLAGS="$XTOOL_WIN_FLAGS -Xswiftc -L$(cygpath -m "${XTOOL_WIN_TOOLS:-$_xtool_projects/xtool-win-tools}")/lib"
unset _xtool_projects
