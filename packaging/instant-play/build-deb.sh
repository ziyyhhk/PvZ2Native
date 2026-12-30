#!/bin/sh
# build-deb.sh -- build an instant-play .deb (amd64).
#
# Installs the PvZ2Native binary + host assets to /opt/pvz2native and a
# `pvz2native` launcher to /usr/bin. First launch downloads the game files
# (libPVZ2.so + data.obb, ~700 MB, once) into the user data dir; after that
# it is press-play.
#
# Inputs (env):
#   PVZ2_BIN_FILE   game binary (default: $DIST/upstream/pvz2 or ./build/pvz2native/pvz2)
#   ASSETS_DIR      host assets dir (default: ./assets)
#   PVZ2_VERSION    package version (default 4.5.2-instant1)
#   OUT_DEB         output .deb (default dist/pvz2native_<version>_amd64.deb)
#   PVZ2_BUNDLE_GAME_DIR  optional PRIVATE local bundle: dir with libPVZ2.so
#                   and data.obb to embed in the package. Do NOT publish
#                   packages built with this set -- those are EA game files.
set -eu
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
VERSION=${PVZ2_VERSION:-4.5.2-instant1}
OUT_DEB=${OUT_DEB:-$ROOT/dist/pvz2native_${VERSION}_amd64.deb}
mkdir -p "$(dirname "$OUT_DEB")"

BIN=${PVZ2_BIN_FILE:-}
[ -n "$BIN" ] || BIN=$ROOT/dist/upstream/pvz2
[ -x "$BIN" ] || BIN=$ROOT/build/pvz2native/pvz2
[ -x "$BIN" ] || { echo "error: PVZ2_BIN_FILE not found/executable (tried $PVZ2_BIN_FILE, dist/upstream/pvz2, build/pvz2native/pvz2)" >&2; exit 1; }
ASSETS_DIR=${ASSETS_DIR:-$ROOT/assets}
[ -d "$ASSETS_DIR" ] || { echo "error: ASSETS_DIR not found: $ASSETS_DIR" >&2; exit 1; }

command -v dpkg-deb >/dev/null 2>&1 || { echo "error: dpkg-deb required" >&2; exit 1; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT INT TERM
PKG=$STAGE/pkg
mkdir -p "$PKG/opt/pvz2native" "$PKG/usr/bin" \
         "$PKG/usr/share/applications" "$PKG/usr/share/pvz2native" \
         "$PKG/usr/share/icons/hicolor/256x256/apps" \
         "$PKG/DEBIAN"

install -m0755 "$BIN" "$PKG/opt/pvz2native/pvz2"
cp -a "$ASSETS_DIR" "$PKG/opt/pvz2native/assets"
rm -f "$PKG/opt/pvz2native/assets/icon.ico"
install -m0755 packaging/instant-play/pvz2-instant.sh "$PKG/opt/pvz2native/pvz2-instant.sh"
install -m0755 packaging/instant-play/extract-game-files.py "$PKG/usr/share/pvz2native/extract-game-files.py"
# keep a copy next to the launcher too (extractor search path)
cp "$PKG/usr/share/pvz2native/extract-game-files.py" "$PKG/opt/pvz2native/extract-game-files.py"

if [ -n "${PVZ2_BUNDLE_GAME_DIR:-}" ]; then
    echo "warning: embedding game files from $PVZ2_BUNDLE_GAME_DIR -- PRIVATE build, do not redistribute" >&2
    mkdir -p "$PKG/opt/pvz2native/game-payload"
    cp "$PVZ2_BUNDLE_GAME_DIR/libPVZ2.so" "$PKG/opt/pvz2native/game-payload/libPVZ2.so"
    cp "$PVZ2_BUNDLE_GAME_DIR/data.obb" "$PKG/opt/pvz2native/game-payload/data.obb"
fi

cat > "$PKG/usr/bin/pvz2native" <<'EOF'
#!/bin/sh
PVZ2_BIN=/opt/pvz2native/pvz2 exec /opt/pvz2native/pvz2-instant.sh "$@"
EOF
chmod 0755 "$PKG/usr/bin/pvz2native"

cat > "$PKG/usr/share/applications/com.github.ziyyhhk.PvZ2Native.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Plants vs. Zombies 2 (Native)
GenericName=PvZ2Native instant play
Comment=Plants vs. Zombies 2 PC port wrapper (first launch downloads game data once)
Exec=pvz2native
Icon=com.github.ziyyhhk.PvZ2Native
Terminal=false
Categories=Game;
Keywords=pvz2;plants;zombies;
EOF

# Icon: largest frame of assets/icon.ico -> png (PIL if available).
python3 - "$ROOT/assets/icon.ico" "$PKG/usr/share/icons/hicolor/256x256/apps/com.github.ziyyhhk.PvZ2Native.png" <<'PYEOF' || true
import sys
try:
    from PIL import Image
except ImportError:
    raise SystemExit(0)
src, dst = sys.argv[1], sys.argv[2]
im = Image.open(src)
best = None
for i in range(getattr(im, "n_frames", 1)):
    im.seek(i)
    if best is None or im.size[0] * im.size[1] > best.size[0] * best.size[1]:
        best = im.copy()
if best:
    best.save(dst)
PYEOF

cat > "$PKG/DEBIAN/control" <<EOF
Package: pvz2native
Version: $VERSION
Section: games
Priority: optional
Architecture: amd64
Maintainer: ziyyhhk <ziyyhhk@users.noreply.github.com>
Depends: libc6, libstdc++6, python3, curl
Recommends: zenity
Homepage: https://github.com/ziyyhhk/PvZ2Native
Description: Plants vs. Zombies 2 PC port wrapper (instant play)
 Runs the Android libPVZ2.so (ARM32) on x86_64 Linux via a JIT.
 First launch downloads the game data (libPVZ2.so + data.obb) once
 from archive.org into ~/.local/share/PvZ2Native/game, then it is
 press-play. Set PVZ2_AUTO_DOWNLOAD=0 to supply your own files.
EOF

dpkg-deb --root-owner-group --build "$PKG" "$OUT_DEB"
echo "built: $OUT_DEB"
dpkg-deb --info "$OUT_DEB" | head -15
