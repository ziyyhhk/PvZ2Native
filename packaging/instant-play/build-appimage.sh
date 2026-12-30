#!/bin/sh
# build-appimage.sh -- build an instant-play AppImage (x86_64).
#
# Unlike upstream compile-appimage.sh (binary only, game files must be placed
# next to it by hand), this AppImage's AppRun is pvz2-instant.sh: on first
# launch it fetches libPVZ2.so + data.obb once (~700 MB) into
# ~/.local/share/PvZ2Native/game and launches. After that: press play.
#
# Inputs (env):
#   PVZ2_BIN_FILE  game binary (default dist/upstream/pvz2 or build/pvz2native/pvz2)
#   ASSETS_DIR     host assets (default ./assets)
#   APPIMAGETOOL   path to appimagetool (default: tools/, else download)
#   OUT_APPIMAGE   output (default dist/PvZ2Native.AppImage)
#   PVZ2_BUNDLE_GAME_DIR  optional PRIVATE embed of game files (do not publish)
set -eu
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
OUT_APPIMAGE=${OUT_APPIMAGE:-$ROOT/dist/PvZ2Native.AppImage}
mkdir -p "$(dirname "$OUT_APPIMAGE")"

BIN=${PVZ2_BIN_FILE:-}
[ -n "$BIN" ] || BIN=$ROOT/dist/upstream/pvz2
[ -x "$BIN" ] || BIN=$ROOT/build/pvz2native/pvz2
[ -x "$BIN" ] || { echo "error: game binary not found" >&2; exit 1; }
ASSETS_DIR=${ASSETS_DIR:-$ROOT/assets}

APPDIR=$(mktemp -d)
chmod 0755 "$APPDIR"
trap 'rm -rf "$APPDIR"' EXIT INT TERM
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/share/pvz2native" \
         "$APPDIR/usr/share/icons/hicolor/256x256/apps" \
         "$APPDIR/usr/share/applications"

install -m0755 "$BIN" "$APPDIR/usr/bin/pvz2"
cp -a "$ASSETS_DIR" "$APPDIR/usr/bin/assets"
install -m0755 packaging/instant-play/pvz2-instant.sh "$APPDIR/usr/share/pvz2native/pvz2-instant.sh"
install -m0755 packaging/instant-play/extract-game-files.py "$APPDIR/usr/share/pvz2native/extract-game-files.py"

if [ -n "${PVZ2_BUNDLE_GAME_DIR:-}" ]; then
    echo "warning: embedding game files from $PVZ2_BUNDLE_GAME_DIR -- PRIVATE build, do not redistribute" >&2
    mkdir -p "$APPDIR/usr/share/pvz2native/game-payload"
    cp "$PVZ2_BUNDLE_GAME_DIR/libPVZ2.so" "$APPDIR/usr/share/pvz2native/game-payload/libPVZ2.so"
    cp "$PVZ2_BUNDLE_GAME_DIR/data.obb" "$APPDIR/usr/share/pvz2native/game-payload/data.obb"
fi

cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
PVZ2_BIN="$HERE/usr/bin/pvz2" exec "$HERE/usr/share/pvz2native/pvz2-instant.sh" "$@"
EOF
chmod 0755 "$APPDIR/AppRun"

cat > "$APPDIR/pvz2.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Plants vs. Zombies 2 (Native)
Comment=PvZ2 desktop port (instant play)
Exec=pvz2
Icon=pvz2
Categories=Game;
Terminal=false
EOF
cp "$APPDIR/pvz2.desktop" "$APPDIR/usr/share/applications/pvz2.desktop"

ICON_OK=$(python3 - "$ROOT/assets/icon.ico" "$APPDIR/pvz2.png" <<'PYEOF'
import sys
try:
    from PIL import Image
except ImportError:
    raise SystemExit(1)
im = Image.open(sys.argv[1]); best = None
for i in range(getattr(im, "n_frames", 1)):
    im.seek(i)
    if best is None or im.size[0]*im.size[1] > best.size[0]*best.size[1]:
        best = im.copy()
if best:
    best.save(sys.argv[2]); print("ok")
PYEOF
)
[ -n "$ICON_OK" ] && cp "$APPDIR/pvz2.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/pvz2.png" || true

TOOL=${APPIMAGETOOL:-}
if [ -z "$TOOL" ] || [ ! -x "$TOOL" ]; then
    mkdir -p "$ROOT/tools"
    TOOL=$ROOT/tools/appimagetool-x86_64.AppImage
    if [ ! -x "$TOOL" ]; then
        echo "downloading appimagetool..."
        curl -fsSL -o "$TOOL" "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
        chmod +x "$TOOL"
    fi
fi

chmod -R a+rX "$APPDIR"
chmod a+rx "$APPDIR/AppRun"
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" "$APPDIR" "$OUT_APPIMAGE" >/dev/null
chmod +x "$OUT_APPIMAGE"
echo "built: $OUT_APPIMAGE"
ls -lh "$OUT_APPIMAGE"
