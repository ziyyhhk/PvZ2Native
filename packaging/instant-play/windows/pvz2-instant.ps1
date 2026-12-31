# pvz2-instant.ps1 -- instant-play launcher for PvZ2Native on Windows.
#
# First run: downloads libPVZ2.so + data.obb once (~700 MB from the
# archive.org item upstream links to) into %LOCALAPPDATA%\PvZ2Native\game.
# Every run after: launches pvz2.exe with --paths.* overrides. Press play.
#
# Env overrides: PVZ2_GAME_DIR, PVZ2_ARCHIVE_URL, PVZ2_AUTO_DOWNLOAD=0.
$ErrorActionPreference = 'Stop'
# PS 5.1 defaults to TLS 1.0/1.1 for Invoke-WebRequest (archive.org needs
# TLS 1.2+) and renders download progress so slowly the transfer crawls.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'

$LocalAppData = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $env:USERPROFILE 'AppData\Local' }
$DataDir = Join-Path $LocalAppData 'PvZ2Native'
$GameDir = if ($env:PVZ2_GAME_DIR) { $env:PVZ2_GAME_DIR } else { Join-Path $DataDir 'game' }
$Exe = Join-Path $PSScriptRoot 'pvz2.exe'
if (-not (Test-Path $Exe)) { $Exe = Join-Path $DataDir 'app\pvz2.exe' }
# Same archive.org item the Linux launcher uses (verified to contain
# libPVZ2.so + the .obb); the separate "-pc" item is a different bundle.
$ArchiveUrl = if ($env:PVZ2_ARCHIVE_URL) { $env:PVZ2_ARCHIVE_URL } else {
    "https://archive.org/download/plants-vs-zombies-2-pc-linux/Plants%20vs.%20Zombies%202%20-%20It's%20About%20Time.zip"
}

function Find-GameFile([string]$Name, [string[]]$Dirs) {
    foreach ($d in $Dirs) {
        if (-not $d -or -not (Test-Path $d)) { continue }
        $hit = Get-ChildItem -Path $d -File -Filter $Name -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    return $null
}

$Search = @($GameDir, (Split-Path $Exe), $PSScriptRoot,
            (Join-Path $PSScriptRoot 'game-payload'),
            (Join-Path $env:USERPROFILE 'Downloads\PvZ2Native-game'))
$So  = Find-GameFile 'libPVZ2.so' $Search
$Obb = Find-GameFile '*.obb' $Search

if (-not $So -or -not $Obb) {
    if ($env:PVZ2_AUTO_DOWNLOAD -eq '0') {
        throw "Missing libPVZ2.so / data.obb. Place them in $GameDir (or set PVZ2_GAME_DIR)."
    }
    New-Item -ItemType Directory -Force -Path $GameDir, (Join-Path $DataDir 'cache') | Out-Null
    $Zip = Join-Path $DataDir 'cache\pvz2-game.zip'
    if (-not (Test-Path $Zip)) {
        Write-Host 'PvZ2Native: first run -- downloading game data (one time, ~700 MB)...'
        Invoke-WebRequest -UseBasicParsing -Uri $ArchiveUrl -OutFile $Zip
    }
    $Tmp = Join-Path $env:TEMP ('pvz2-' + [guid]::NewGuid().ToString('N'))
    Expand-Archive -Path $Zip -DestinationPath $Tmp -Force
    $soHit = Get-ChildItem -Path $Tmp -Recurse -File -Filter 'libPVZ2.so' |
             Sort-Object { $_.FullName -notmatch 'armeabi-v7a' }, { $_.FullName.Length } | Select-Object -First 1
    $obbHit = Get-ChildItem -Path $Tmp -Recurse -File -Filter '*.obb' |
              Sort-Object Length -Descending | Select-Object -First 1
    if (-not $soHit -or -not $obbHit) { throw "libPVZ2.so / .obb not found in downloaded archive." }
    Copy-Item $soHit.FullName (Join-Path $GameDir 'libPVZ2.so') -Force
    Copy-Item $obbHit.FullName (Join-Path $GameDir 'data.obb') -Force
    Remove-Item $Tmp -Recurse -Force
    $So = Join-Path $GameDir 'libPVZ2.so'
    $Obb = Join-Path $GameDir 'data.obb'
}

$SaveDir = Join-Path $DataDir 'save'
New-Item -ItemType Directory -Force -Path $SaveDir | Out-Null

# Save migration: older launches scattered userdata/ + prefs.dat next to the
# exe or in the launch cwd (the engine resolves userdata/ against ".").
# Adopt the first existing save found into the stable save dir (copy once).
$Src = $null
foreach ($d in @($PSScriptRoot, (Get-Location).Path, $env:USERPROFILE)) {
    if ($d -and (Test-Path (Join-Path $d 'userdata'))) { $Src = $d; break }
}
if (-not $Src) {
    foreach ($d in @($PSScriptRoot, (Get-Location).Path, $env:USERPROFILE)) {
        if ($d -and (Test-Path (Join-Path $d 'prefs.dat'))) { $Src = $d; break }
    }
}
if ($Src -and $Src -ne $SaveDir) {
    if (-not (Test-Path (Join-Path $SaveDir 'userdata')) -and (Test-Path (Join-Path $Src 'userdata'))) {
        Copy-Item (Join-Path $Src 'userdata') $SaveDir -Recurse -Force
        Write-Host "PvZ2Native: migrated save userdata/ from $Src"
    }
    if (-not (Test-Path (Join-Path $SaveDir 'prefs.dat')) -and (Test-Path (Join-Path $Src 'prefs.dat'))) {
        Copy-Item (Join-Path $Src 'prefs.dat') $SaveDir -Force
        Write-Host "PvZ2Native: migrated prefs.dat from $Src"
    }
}

$ArgsList = @("--paths.so=$So", "--paths.obb=$Obb", "--paths.save=$SaveDir") + $args
# Working directory = save dir, so the engine's cwd-relative userdata/ lands
# in the stable save dir no matter how the game was launched.
Start-Process -FilePath $Exe -ArgumentList $ArgsList -WorkingDirectory $SaveDir
