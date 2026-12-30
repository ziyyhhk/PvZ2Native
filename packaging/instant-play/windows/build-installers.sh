#!/bin/sh
# build-installers.sh -- build PvZ2Native-Setup.exe (NSIS) and PvZ2Native.msi
# (WiX source PvZ2Native.wxs; built with wixl/msitools on Linux when present,
#  or with the WiX toolset on Windows).
#
# Inputs (env): PVZ2_EXE_FILE (default dist/upstream/pvz2.exe or build output),
#               MAKENSIS, WIXL (tool paths), PVZ2_BUNDLE_GAME_DIR (PRIVATE only)
set -eu
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)
WIN=$ROOT/packaging/instant-play/windows
OUT=$ROOT/dist
mkdir -p "$OUT"

EXE=${PVZ2_EXE_FILE:-}
[ -n "$EXE" ] || EXE=$ROOT/dist/upstream/pvz2.exe
[ -f "$EXE" ] || EXE=$ROOT/build/pvz2native/pvz2.exe
[ -f "$EXE" ] || { echo "error: pvz2.exe not found (set PVZ2_EXE_FILE)" >&2; exit 1; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT INT TERM
cp "$EXE" "$STAGE/pvz2.exe"
cp "$WIN/pvz2-instant.cmd" "$WIN/pvz2-instant.ps1" "$WIN/PvZ2Native.nsi" "$WIN/PvZ2Native.wxs" "$WIN/PvZ2Native.wix4.wxs" "$STAGE/"
if [ -n "${PVZ2_BUNDLE_GAME_DIR:-}" ]; then
    echo "warning: embedding game files -- PRIVATE build, do not redistribute" >&2
    mkdir -p "$STAGE/game-payload"
    cp "$PVZ2_BUNDLE_GAME_DIR/libPVZ2.so" "$STAGE/game-payload/libPVZ2.so"
    cp "$PVZ2_BUNDLE_GAME_DIR/data.obb" "$STAGE/game-payload/data.obb"
fi

# --- NSIS .exe ---------------------------------------------------------------
MAKENSIS=${MAKENSIS:-$(command -v makensis || true)}
if [ -n "$MAKENSIS" ]; then
    # NSI OutFile is relative to the script; run it from $STAGE.
    (cd "$STAGE" && sed 's#^OutFile .*#OutFile "'"$OUT"'/PvZ2Native-Setup.exe"#' PvZ2Native.nsi > PvZ2Native-build.nsi \
        && "$MAKENSIS" -V2 PvZ2Native-build.nsi)
    echo "built: $OUT/PvZ2Native-Setup.exe"
else
    echo "warning: makensis not found -- skipping .exe (apt install nsis, or build on Windows)" >&2
fi

# --- MSI ---------------------------------------------------------------------
WIXL=${WIXL:-$(command -v wixl || true)}
WIX=${WIX:-$(command -v wix || true)}
if [ -n "$WIXL" ]; then
    (cd "$STAGE" && "$WIXL" PvZ2Native.wxs "$OUT/PvZ2Native.msi") \
        && echo "built: $OUT/PvZ2Native.msi" \
        || echo "warning: wixl failed -- build PvZ2Native.wxs with WiX on Windows" >&2
elif [ -n "$WIX" ]; then
    (cd "$STAGE" && "$WIX" build PvZ2Native.wix4.wxs -o "$OUT/PvZ2Native.msi") \
        && echo "built: $OUT/PvZ2Native.msi" \
        || echo "warning: wix failed -- see PvZ2Native.wix4.wxs (dotnet tool install --global wix)" >&2
else
    echo "warning: neither wixl nor wix found -- skipping .msi (install msitools, or: dotnet tool install --global wix, then rerun)" >&2
fi
ls -lh "$OUT"/PvZ2Native-Setup.exe "$OUT"/PvZ2Native.msi 2>/dev/null || true
