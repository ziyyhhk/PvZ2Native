# PvZ2Native instant play packaging

Press play, game starts. The upstream binary needs the real Android game
files (`libPVZ2.so` + `data.obb`) next to it; these packages automate that.

## How it works

`pvz2-instant.sh` (Linux) / `pvz2-instant.ps1` (Windows) is the entry point
for every package:

1. Look for `libPVZ2.so` + a `.obb` in: `$PVZ2_GAME_DIR`,
   `~/.local/share/PvZ2Native/game`, next to the app/AppImage, a packaged
   `game-payload/` dir, `~/Downloads/PvZ2Native-game`.
2. If missing: **first run only** — download once (~700 MB) from
   `$PVZ2_ARCHIVE_URL` (default: the archive.org item linked from the
   upstream release notes), extract `libPVZ2.so` (armeabi-v7a preferred)
   and the largest `.obb` as `data.obb` into the user data dir.
3. Launch the real binary with
   `--paths.so=… --paths.obb=…` (+ `--paths.save=…` when the install dir is
   read-only). Later runs skip straight to step 3.

Set `PVZ2_AUTO_DOWNLOAD=0` to never download and supply your own legally
obtained files via `PVZ2_GAME_DIR` or by placing them next to the app.

Saves: the engine resolves `userdata/` against the process cwd, so the
launcher always runs the game from a stable save dir
(`~/.local/share/PvZ2Native/save` on Linux, `%LOCALAPPDATA%\PvZ2Native\save`
on Windows) and passes it as `--paths.save`. Existing
`userdata/` + `prefs.dat` next to the app/in the launch folder migrate there once.
Resolved `so`/`obb`/`save` paths are also written to the host `config.ini`
(when writable), so a direct binary launch finds the game files too.

## Packages

| File | Build | Needs |
|---|---|---|
| `PvZ2Native.AppImage` | `build-appimage.sh` | appimagetool (auto-downloaded) |
| `PvZ2Native.flatpak` | `build-flatpak.sh` | `flatpak-builder`, flathub (user ok) |
| `pvz2native_4.5.2-instant1_amd64.deb` | `build-deb.sh` | `dpkg-deb` |
| `PvZ2Native-Setup.exe` | `windows/build-installers.sh` | `makensis` (NSIS) |
| `PvZ2Native.msi` | `windows/build-installers.sh` | `wixl` (msitools) or WiX on Windows |

`build-all.sh` builds all of them into `dist/`, reusing the upstream
release binaries (`dist/upstream/`, fetched by `download-upstream.sh`)
when no local compile exists.

## GitHub Actions (the normal way)

`.github/workflows/instant-play-packages.yml` builds everything in the
cloud — nothing is built locally:

- **Linux job** (`ubuntu-24.04`): `.deb`, AppImage, Flatpak, `Setup.exe`
  (NSIS), plus `.msi` via `wixl` when the runner's msitools ships it.
- **Windows job** (`windows-latest`): `PvZ2Native.msi` via WiX 5
  (`windows/build-msi.ps1`).
- **Release job**: publishes all five files as one GitHub Release.

Run it from the Actions tab (**Instant-play packages → Run workflow**,
choose the release tag) or push a `v*-instant*` tag.

## Game files are not redistributed

Public packages contain only the PvZ2Native port + launcher. EA's
`libPVZ2.so`/`data.obb` are fetched on first run or supplied by the user.

For a **private** local all-in-one pack (your own files, on your own
machine), set `PVZ2_BUNDLE_GAME_DIR=/path/to/dir-with-libPVZ2.so-and-data.obb`
before building: the game files are embedded and the first launch is
instant with no download. Do not publish builds made that way.

## Env vars

`PVZ2_BIN`, `PVZ2_GAME_DIR`, `PVZ2_DATA_DIR`, `PVZ2_ARCHIVE_URL`,
`PVZ2_AUTO_DOWNLOAD`, `PVZ2_FORCE_DOWNLOAD`, `PVZ2_BIN_FILE`,
`PVZ2_EXE_FILE`, `PVZ2_BUNDLE_GAME_DIR` — see script headers.
