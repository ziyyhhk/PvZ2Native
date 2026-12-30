#!/bin/sh
# download-upstream.sh -- fetch the upstream release binaries into dist/upstream/
#   pvz2      (Linux x86_64, from PvZ2Native-v4.5.2-Linux.zip)
#   pvz2.exe  (Windows x86_64, from PvZ2Native-v4.5.2-Windows.zip)
# Tag: $PVZ2_UPSTREAM_TAG (default v2026.10.24). Used by GitHub Actions and
# by build-all.sh. Idempotent: skips files that already exist.
set -eu
cd "$(dirname "$0")/../.."
TAG=${PVZ2_UPSTREAM_TAG:-v2026.10.24}
BASE=https://github.com/ea192000/PvZ2Native/releases/download/$TAG
mkdir -p dist/upstream
cd dist/upstream

fetch_member() { # fetch_member <zip-url> <member-basename> <dest>
    _url=$1; _member=$2; _dest=$3
    [ -s "$_dest" ] && return 0
    echo "downloading $_member from $TAG ..."
    curl -fsSL -o ".tmp-$4.zip" "$_url"
    python3 - "$_member" "$_dest" ".tmp-$4.zip" <<'PYEOF'
import sys, zipfile
member, dest, zpath = sys.argv[1], sys.argv[2], sys.argv[3]
with zipfile.ZipFile(zpath) as z:
    hits = [n for n in z.namelist() if n.endswith("/" + member) or n == member]
    if not hits:
        raise SystemExit(f"error: {member} not in {zpath}: {z.namelist()[:5]}")
    open(dest, "wb").write(z.read(hits[0]))
PYEOF
    rm -f ".tmp-$4.zip"
}

fetch_member "$BASE/PvZ2Native-v4.5.2-Linux.zip" pvz2 pvz2 linux
chmod +x pvz2
fetch_member "$BASE/PvZ2Native-v4.5.2-Windows.zip" pvz2.exe pvz2.exe windows
ls -lh pvz2 pvz2.exe
