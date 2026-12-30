#!/bin/sh
# build-all.sh -- build every instant-play package into dist/:
#   PvZ2Native.AppImage, PvZ2Native.flatpak, pvz2native_<ver>_amd64.deb,
#   PvZ2Native-Setup.exe, PvZ2Native.msi
#
# Reuses upstream release binaries (v2026.10.24) when no local build exists:
# downloads them to dist/upstream/. Set PVZ2_BIN_FILE / PVZ2_EXE_FILE to use
# a locally compiled binary instead. Set PVZ2_UPSTREAM_TAG to override.
#
# PVZ2_BUNDLE_GAME_DIR=<dir with libPVZ2.so+data.obb> embeds the game files
# for a PRIVATE local instant pack. Never publish such builds: those files
# are EA's copyrighted game data. Public packages fetch them on first run.
set -eu
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
# Preferred: build in GitHub Actions (.github/workflows/instant-play-packages.yml).
# This script is the local equivalent for maintainers who cannot use Actions.
sh packaging/instant-play/download-upstream.sh

export PVZ2_BIN_FILE=${PVZ2_BIN_FILE:-$ROOT/dist/upstream/pvz2}
export PVZ2_EXE_FILE=${PVZ2_EXE_FILE:-$ROOT/dist/upstream/pvz2.exe}

run() {
    echo "=== $* ==="
    "$@" || echo "warning: $1 failed (see above) -- continuing with other packages" >&2
}
run packaging/instant-play/build-deb.sh
run packaging/instant-play/build-appimage.sh
run packaging/instant-play/build-flatpak.sh
run packaging/instant-play/windows/build-installers.sh

echo "=== dist/ ==="
ls -lh "$ROOT/dist"/*.AppImage "$ROOT/dist"/*.flatpak "$ROOT/dist"/*.deb \
       "$ROOT/dist"/*.exe "$ROOT/dist"/*.msi 2>/dev/null || ls -lh "$ROOT/dist"
