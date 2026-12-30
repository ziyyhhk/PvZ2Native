#!/bin/sh
# pvz2-instant.sh -- instant-play launcher for PvZ2Native.
#
# The upstream PvZ2Native binary needs two files next to it at runtime:
#   libPVZ2.so  (the real Android game library, ARM32)
#   data.obb    (the game data, a.k.a. main.<version>.com.ea.game.pvz2_*.obb)
#
# This launcher makes first run painless:
#   1. looks for those files (env, user data dir, next to the app, package
#      payload, ~/Downloads/PvZ2Native-game)
#   2. if missing, downloads them ONCE from $PVZ2_ARCHIVE_URL (default: the
#      archive.org item upstream links to) into the user data dir
#   3. launches the real binary with --paths.so=/--paths.obb= overrides
#
# After the first download everything is local: press play, game starts.
#
# Env overrides:
#   PVZ2_BIN             game binary (default: pvz2 next to this script)
#   PVZ2_GAME_DIR        dir holding libPVZ2.so + *.obb (bring your own)
#   PVZ2_DATA_DIR        writable state dir (default $XDG_DATA_HOME/PvZ2Native)
#   PVZ2_ARCHIVE_URL     zip/pack to fetch game files from on first run
#   PVZ2_AUTO_DOWNLOAD   1 (default) fetch if missing, 0 = never fetch
#   PVZ2_FORCE_DOWNLOAD  1 = re-fetch even if a cached zip exists
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

# --- locate the real binary -------------------------------------------------
PVZ2_BIN=${PVZ2_BIN:-}
if [ -z "$PVZ2_BIN" ]; then
    if [ -n "${APPDIR:-}" ] && [ -x "$APPDIR/usr/bin/pvz2" ]; then
        PVZ2_BIN="$APPDIR/usr/bin/pvz2"
    elif [ -x "$SCRIPT_DIR/pvz2" ]; then
        PVZ2_BIN="$SCRIPT_DIR/pvz2"
    elif [ -x "$SCRIPT_DIR/../pvz2" ]; then
        PVZ2_BIN="$SCRIPT_DIR/../pvz2"
    elif [ -x "/opt/pvz2native/pvz2" ]; then
        PVZ2_BIN="/opt/pvz2native/pvz2"
    elif [ -x "/app/bin/pvz2" ]; then
        PVZ2_BIN="/app/bin/pvz2"
    else
        PVZ2_BIN="$SCRIPT_DIR/pvz2"
    fi
fi
BIN_DIR=$(dirname -- "$PVZ2_BIN")

# Where upstream looks for config.ini/saves: next to the .AppImage when run
# as an AppImage, else next to the binary.
if [ -n "${APPIMAGE:-}" ]; then
    HOST_DIR=$(dirname -- "$APPIMAGE")
else
    HOST_DIR=$BIN_DIR
fi

# --- dirs -------------------------------------------------------------------
DATA_DIR=${PVZ2_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/PvZ2Native}
GAME_DIR=${PVZ2_GAME_DIR:-$DATA_DIR/game}
CACHE_DIR=$DATA_DIR/cache
AUTO_DOWNLOAD=${PVZ2_AUTO_DOWNLOAD:-1}
ARCHIVE_URL=${PVZ2_ARCHIVE_URL:-"https://archive.org/download/plants-vs-zombies-2-pc-linux/Plants%20vs.%20Zombies%202%20-%20It's%20About%20Time.zip"}

# Extractor shipped next to this script, or in the usual install/share dirs.
EXTRACTOR=""
for _c in \
    "$SCRIPT_DIR/extract-game-files.py" \
    "${APPDIR:-/nonexistent}/usr/share/pvz2native/extract-game-files.py" \
    "/app/share/pvz2native/extract-game-files.py" \
    "/usr/share/pvz2native/extract-game-files.py" \
    "/opt/pvz2native/extract-game-files.py"; do
    [ -f "$_c" ] && EXTRACTOR=$_c && break
done

err() {
    printf 'pvz2-instant: %s\n' "$*" >&2
    if [ -n "${DISPLAY:-}" ] && command -v zenity >/dev/null 2>&1; then
        zenity --error --title="PvZ2Native" --text="$*" >/dev/null 2>&1 || true
    fi
}

find_in() { # find_in <file-glob-name> <dir...> : echo first match dir/file
    _name=$1; shift
    for _d in "$@"; do
        [ -n "$_d" ] && [ -d "$_d" ] || continue
        for _f in "$_d"/$_name; do
            [ -f "$_f" ] && { printf '%s\n' "$_f"; return 0; }
        done
    done
    return 1
}

CANDIDATES="$GAME_DIR $DATA_DIR/game $HOST_DIR $BIN_DIR \
$SCRIPT_DIR/game-payload $BIN_DIR/game-payload \
/app/share/pvz2native/game-payload /usr/share/pvz2native/game-payload \
/opt/pvz2native/game-payload \
$HOME/Downloads/PvZ2Native-game $HOME/Downloads/pvz2-game"

SO_FILE=$(find_in 'libPVZ2.so' $CANDIDATES || true)
# shellcheck disable=SC2086
OBB_FILE=$(find_in '*.obb' $CANDIDATES || true)

# --- first-run fetch ---------------------------------------------------------
fetch_game_files() {
    command -v curl >/dev/null 2>&1 || { err "curl required for first-run download, or place libPVZ2.so + data.obb in $GAME_DIR"; return 1; }
    mkdir -p "$GAME_DIR" "$CACHE_DIR"
    _zip=$CACHE_DIR/pvz2-game.zip
    if [ "${PVZ2_FORCE_DOWNLOAD:-0}" != "1" ] && [ ! -s "$_zip" ]; then
        printf 'pvz2-instant: first run -- downloading game data (one time, ~700 MB) from archive.org ...\n' >&2
        if [ -n "${DISPLAY:-}" ] && command -v zenity >/dev/null 2>&1; then
            _fifo=$(mktemp -u)
            mkfifo "$_fifo"
            curl -L --fail --progress-bar -o "$_zip.tmp" "$ARCHIVE_URL" 2>"$_fifo" &
            _pid=$!
            zenity --progress --auto-close --no-cancel --title="PvZ2Native" \
                --text="First run: downloading PvZ2 game data (one time)..." \
                --percentage=0 <"$_fifo" >/dev/null 2>&1 || true
            wait "$_pid" || { rm -f "$_zip.tmp" "$_fifo"; return 1; }
            rm -f "$_fifo"
        else
            curl -L --fail --progress-bar -o "$_zip.tmp" "$ARCHIVE_URL" || return 1
        fi
        mv "$_zip.tmp" "$_zip"
    fi
    printf 'pvz2-instant: extracting libPVZ2.so + data.obb ...\n' >&2
    if [ -n "$EXTRACTOR" ] && command -v python3 >/dev/null 2>&1; then
        python3 "$EXTRACTOR" "$_zip" "$GAME_DIR"
    elif command -v unzip >/dev/null 2>&1; then
        _tmp=$(mktemp -d)
        unzip -q -o "$_zip" -d "$_tmp" || return 1
        _so=$(find "$_tmp" -name libPVZ2.so | grep -m1 armeabi-v7a || find "$_tmp" -name libPVZ2.so | head -n1)
        _obb=$(find "$_tmp" -name '*.obb' | head -n1)
        [ -n "$_so" ] && cp "$_so" "$GAME_DIR/libPVZ2.so"
        [ -n "$_obb" ] && cp "$_obb" "$GAME_DIR/data.obb"
        rm -rf "$_tmp"
        [ -f "$GAME_DIR/libPVZ2.so" ] && [ -f "$GAME_DIR/data.obb" ]
    else
        err "python3 or unzip required to extract game data"
        return 1
    fi
}

if [ -z "$SO_FILE" ] || [ -z "$OBB_FILE" ]; then
    if [ "$AUTO_DOWNLOAD" = "1" ]; then
        fetch_game_files || err "Download failed. Put libPVZ2.so + data.obb in $GAME_DIR (or set PVZ2_GAME_DIR) and retry."
    else
        err "Missing game files. Put libPVZ2.so + data.obb in $GAME_DIR (or set PVZ2_GAME_DIR)."
    fi
    SO_FILE=$(find_in 'libPVZ2.so' $CANDIDATES || true)
    # shellcheck disable=SC2086
    OBB_FILE=$(find_in '*.obb' $CANDIDATES || true)
    if [ -z "$SO_FILE" ] || [ -z "$OBB_FILE" ]; then
        err "libPVZ2.so and/or .obb still missing (looked in: $CANDIDATES). Aborting."
        exit 1
    fi
fi

# --- launch ------------------------------------------------------------------
# Respect explicit user --paths.* args; only fill in what is missing.
ORIG_CWD=$PWD
SAVE_DIR=$DATA_DIR/save
HAVE_SO=0; HAVE_OBB=0; HAVE_SAVE=0
for _a in "$@"; do
    case "$_a" in
        --paths.so=*|--so=*) HAVE_SO=1 ;;
        --paths.obb=*|--obb=*) HAVE_OBB=1 ;;
        --paths.save=*)
            HAVE_SAVE=1
            _sv=${_a#--paths.save=}
            case "$_sv" in
                /*) SAVE_DIR=$_sv ;;
                *) SAVE_DIR=$HOST_DIR/$_sv ;;
            esac
            ;;
    esac
done
mkdir -p "$SAVE_DIR"

# Save migration: older launches scattered userdata/ + prefs.dat next to the
# app or in the launch cwd (the engine resolves userdata/ against ".").
# Adopt the first existing save found into the stable save dir (copy once).
_src=""
for _d in "$HOST_DIR" "$ORIG_CWD" "$BIN_DIR" "$HOME" "$HOME/Desktop" "$HOME/Downloads"; do
    [ -n "$_d" ] && [ -d "$_d/userdata" ] && { _src=$_d; break; }
done
if [ -z "$_src" ]; then
    for _d in "$HOST_DIR" "$ORIG_CWD" "$BIN_DIR" "$HOME" "$HOME/Desktop" "$HOME/Downloads"; do
        [ -n "$_d" ] && [ -f "$_d/prefs.dat" ] && { _src=$_d; break; }
    done
fi
if [ -n "$_src" ] && [ "$_src" != "$SAVE_DIR" ]; then
    if [ ! -d "$SAVE_DIR/userdata" ] && [ -d "$_src/userdata" ]; then
        cp -a "$_src/userdata" "$SAVE_DIR/userdata" \
            && printf 'pvz2-instant: migrated save userdata/ from %s\n' "$_src" >&2
    fi
    if [ ! -f "$SAVE_DIR/prefs.dat" ] && [ -f "$_src/prefs.dat" ]; then
        cp "$_src/prefs.dat" "$SAVE_DIR/prefs.dat" \
            && printf 'pvz2-instant: migrated prefs.dat from %s\n' "$_src" >&2
    fi
fi

# Persist the resolved paths into <host>/config.ini (when writable) so even a
# direct binary launch finds the game files. Only keys the launcher resolved
# (not user --paths.* overrides) are written.
write_host_config() {
    [ -w "$HOST_DIR" ] || return 0
    _keys=""
    [ "$HAVE_SO" = "0" ] && _keys="$_keys so"
    [ "$HAVE_OBB" = "0" ] && _keys="$_keys obb"
    [ "$HAVE_SAVE" = "0" ] && _keys="$_keys save"
    [ -n "$_keys" ] || return 0
    if command -v python3 >/dev/null 2>&1; then
        PVZ2_CFG="$HOST_DIR/config.ini" PVZ2_CFG_KEYS="$_keys" \
        PVZ2_CFG_SO="$SO_FILE" PVZ2_CFG_OBB="$OBB_FILE" PVZ2_CFG_SAVE="$SAVE_DIR" \
        python3 - <<'PYEOF' || true
import os, re
from pathlib import Path
cfg = Path(os.environ["PVZ2_CFG"])
allvals = {"so": os.environ["PVZ2_CFG_SO"], "obb": os.environ["PVZ2_CFG_OBB"],
           "save": os.environ["PVZ2_CFG_SAVE"]}
vals = {k: allvals[k] for k in os.environ["PVZ2_CFG_KEYS"].split() if k in allvals}
lines = cfg.read_text(errors="replace").splitlines() if cfg.exists() else []
out, section, seen, saw_paths = [], None, set(), False
for ln in lines:
    m = re.match(r"\s*\[(.+)\]", ln)
    if m:
        if section == "paths":
            for k, v in vals.items():
                if k not in seen:
                    out.append(f"{k} = {v}"); seen.add(k)
        section = m.group(1).strip().lower()
        saw_paths = saw_paths or section == "paths"
        out.append(ln); continue
    m = re.match(r"\s*;?\s*(so|obb|save)\s*=", ln) if section == "paths" else None
    if m and m.group(1) in vals:
        k = m.group(1)
        if k not in seen:
            out.append(f"{k} = {vals[k]}"); seen.add(k)
        continue
    out.append(ln)
if section == "paths":
    for k, v in vals.items():
        if k not in seen:
            out.append(f"{k} = {v}")
elif not saw_paths:
    out += ["", "[paths]"] + [f"{k} = {v}" for k, v in vals.items()]
cfg.write_text("\n".join(out) + "\n")
PYEOF
    elif [ ! -f "$HOST_DIR/config.ini" ]; then
        printf '[paths]\nso = %s\nobb = %s\nsave = %s\n' \
            "$SO_FILE" "$OBB_FILE" "$SAVE_DIR" > "$HOST_DIR/config.ini" || true
    fi
}
write_host_config || true

[ "$HAVE_SO" = "0" ] && set -- "$@" "--paths.so=$SO_FILE"
[ "$HAVE_OBB" = "0" ] && set -- "$@" "--paths.obb=$OBB_FILE"
[ "$HAVE_SAVE" = "0" ] && set -- "$@" "--paths.save=$SAVE_DIR"

# The engine resolves userdata/ against the cwd ("Resources_GetUserDataFolder"
# returns "."), so run from the stable save dir: saves land in the same place
# no matter where/by what the game was launched from.
cd "$SAVE_DIR" || err "cannot cd to save dir $SAVE_DIR"
printf 'pvz2-instant: save dir %s\n' "$SAVE_DIR" >&2
exec "$PVZ2_BIN" "$@"
