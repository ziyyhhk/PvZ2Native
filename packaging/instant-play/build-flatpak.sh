#!/bin/sh
# build-flatpak.sh -- build a single-file instant-play Flatpak bundle.
#
# Requires: flatpak-builder, flathub remote (user install ok), network for
# the Freedesktop runtime/SDK download on first build.
#
# Inputs (env): PVZ2_BIN_FILE, ASSETS_DIR, OUT_FLATPAK
#               (default dist/PvZ2Native.flatpak), PVZ2_BUNDLE_GAME_DIR
#               (PRIVATE embed -- do not publish bundles built with it set)
set -eu
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
OUT_FLATPAK=${OUT_FLATPAK:-$ROOT/dist/PvZ2Native.flatpak}
mkdir -p "$(dirname "$OUT_FLATPAK")"

BIN=${PVZ2_BIN_FILE:-}
[ -n "$BIN" ] || BIN=$ROOT/dist/upstream/pvz2
[ -x "$BIN" ] || BIN=$ROOT/build/pvz2native/pvz2
[ -x "$BIN" ] || { echo "error: game binary not found" >&2; exit 1; }
ASSETS_DIR=${ASSETS_DIR:-$ROOT/assets}

command -v flatpak-builder >/dev/null 2>&1 || { echo "error: flatpak-builder required (sudo apt install flatpak-builder)" >&2; exit 1; }
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT INT TERM
mkdir -p "$STAGE/bin" "$STAGE/share/pvz2native"
install -m0755 "$BIN" "$STAGE/bin/pvz2"
cp -a "$ASSETS_DIR" "$STAGE/share/pvz2native/assets"
install -m0755 packaging/instant-play/pvz2-instant.sh "$STAGE/share/pvz2native/pvz2-instant.sh"
install -m0755 packaging/instant-play/extract-game-files.py "$STAGE/share/pvz2native/extract-game-files.py"
if [ -n "${PVZ2_BUNDLE_GAME_DIR:-}" ]; then
    echo "warning: embedding game files -- PRIVATE build, do not redistribute" >&2
    mkdir -p "$STAGE/share/pvz2native/game-payload"
    cp "$PVZ2_BUNDLE_GAME_DIR/libPVZ2.so" "$STAGE/share/pvz2native/game-payload/libPVZ2.so"
    cp "$PVZ2_BUNDLE_GAME_DIR/data.obb" "$STAGE/share/pvz2native/game-payload/data.obb"
fi
# payload search paths used by the launcher include /app/share/pvz2native/game-payload
cat > "$STAGE/bin/pvz2native" <<'EOF'
#!/bin/sh
PVZ2_BIN=/app/bin/pvz2 exec /app/share/pvz2native/pvz2-instant.sh "$@"
EOF
chmod 0755 "$STAGE/bin/pvz2native"

ICON_ARG=""
if python3 - "$ROOT/assets/icon.ico" "$STAGE/pvz2.png" <<'PYEOF' 2>/dev/null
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
    best.save(sys.argv[2])
PYEOF
then
    ICON_ARG="--filesystem=host"
fi
[ -n "$ICON_ARG" ] || true
ICON_INSTALL=""
[ -f "$STAGE/pvz2.png" ] && ICON_INSTALL="      - install -Dm0644 pvz2.png /app/share/icons/hicolor/256x256/apps/com.github.ziyyhhk.PvZ2Native.png"

cat > "$STAGE/manifest.yml" <<EOF
app-id: com.github.ziyyhhk.PvZ2Native
runtime: org.freedesktop.Platform
runtime-version: '23.08'
sdk: org.freedesktop.Sdk
command: pvz2native
finish-args:
  - --share=ipc
  - --socket=wayland
  - --socket=x11
  - --socket=pulseaudio
  - --share=network
  - --device=all
  - --env=SDL_AUDIODRIVER=pulse
modules:
  - name: pvz2native
    buildsystem: simple
    build-commands:
      - install -Dm0755 bin/pvz2 /app/bin/pvz2
      - install -Dm0755 bin/pvz2native /app/bin/pvz2native
      - install -Dm0755 share/pvz2native/pvz2-instant.sh /app/share/pvz2native/pvz2-instant.sh
      - install -Dm0755 share/pvz2native/extract-game-files.py /app/share/pvz2native/extract-game-files.py
      - cp -a share/pvz2native/assets /app/bin/assets
      - install -Dm0644 pvz2.desktop /app/share/applications/com.github.ziyyhhk.PvZ2Native.desktop
${ICON_INSTALL}
    sources:
      - type: dir
        path: .
EOF

cat > "$STAGE/pvz2.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Plants vs. Zombies 2 (Native)
Comment=PvZ2 desktop port (instant play)
Exec=pvz2native
Icon=com.github.ziyyhhk.PvZ2Native
Terminal=false
Categories=Game;
EOF

BUILD=$STAGE/build; REPO=$STAGE/repo
flatpak-builder --user --install-deps-from=flathub --force-clean --repo="$REPO" "$BUILD" "$STAGE/manifest.yml"
flatpak build-bundle "$REPO" "$OUT_FLATPAK" com.github.ziyyhhk.PvZ2Native
echo "built: $OUT_FLATPAK"
ls -lh "$OUT_FLATPAK"
