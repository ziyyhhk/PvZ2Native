# pvz2-instant.ps1 -- instant-play launcher for PvZ2Native on Windows.
#
# First run: downloads libPVZ2.so + data.obb once (~700 MB from the
# archive.org item upstream links to) into %LOCALAPPDATA%\PvZ2Native\game.
# Every run after: launches pvz2.exe with --paths.* overrides. Press play.
#
# Env overrides: PVZ2_GAME_DIR, PVZ2_ARCHIVE_URL, PVZ2_AUTO_DOWNLOAD=0.
$ErrorActionPreference = 'Stop'

$DataDir = Join-Path $env:LOCALAPPDATA 'PvZ2Native'
$GameDir = if ($env:PVZ2_GAME_DIR) { $env:PVZ2_GAME_DIR } else { Join-Path $DataDir 'game' }
$Exe = Join-Path $PSScriptRoot 'pvz2.exe'
if (-not (Test-Path $Exe)) { $Exe = Join-Path $DataDir 'app\pvz2.exe' }
$ArchiveUrl = if ($env:PVZ2_ARCHIVE_URL) { $env:PVZ2_ARCHIVE_URL } else {
    "https://archive.org/download/plants-vs-zombies-2-pc/Plants%20vs.%20Zombies%202%20-%20It's%20About%20Time.zip"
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
        Invoke-WebRequest -Uri $ArchiveUrl -OutFile $Zip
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
$ArgsList = @("--paths.so=$So", "--paths.obb=$Obb", "--paths.save=$SaveDir") + $args
Start-Process -FilePath $Exe -ArgumentList $ArgsList
