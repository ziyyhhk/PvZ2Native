#!/usr/bin/env python3
"""Extract libPVZ2.so + data.obb from an archive.org PvZ2 zip.

Usage: extract-game-files.py <zip> <dest-dir>

Picks, recursively:
  * libPVZ2.so  -- prefers an armeabi-v7a build (the one PvZ2Native targets)
  * *.obb       -- the largest .obb (the full game data), saved as data.obb

Prints the two destination paths on stdout. Exits non-zero if either file
is missing from the archive.
"""
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path


def pick_so(names):
    cands = [n for n in names if n.endswith("libPVZ2.so") and not n.endswith("/")]
    if not cands:
        return None
    for pref in ("armeabi-v7a",):
        hit = [c for c in cands if pref in c]
        if hit:
            return min(hit, key=len)
    return min(cands, key=len)


def pick_obb(zf, names):
    cands = [n for n in names if n.lower().endswith(".obb")]
    if not cands:
        return None
    return max(cands, key=lambda n: zf.getinfo(n).file_size)


def stream_extract(zf, member, dest: Path):
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".tmp")
    with zf.open(member) as src, open(tmp, "wb") as out:
        shutil.copyfileobj(src, out, length=1024 * 1024)
    tmp.replace(dest)


def main(argv):
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    zip_path, dest_dir = Path(argv[1]), Path(argv[2])
    dest_dir.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(zip_path) as zf:
        names = zf.namelist()
        so, obb = pick_so(names), pick_obb(zf, names)
        if so is None:
            print(f"error: no libPVZ2.so in {zip_path}", file=sys.stderr)
            return 1
        if obb is None:
            print(f"error: no .obb in {zip_path}", file=sys.stderr)
            return 1
        so_dest = dest_dir / "libPVZ2.so"
        obb_dest = dest_dir / "data.obb"
        stream_extract(zf, so, so_dest)
        stream_extract(zf, obb, obb_dest)
    print(so_dest)
    print(obb_dest)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
