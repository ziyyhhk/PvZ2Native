# build-msi.ps1 -- build PvZ2Native.msi on Windows (used by GitHub Actions
# windows-latest job; also runnable locally on Windows).
#
# - requires a pvz2.exe COMPILED FROM THIS REPO's source (set PVZ2_EXE_FILE,
#   or place it at dist\upstream\pvz2.exe / build-win\pvz2native\Release\pvz2.exe).
#   Never falls back to downloading upstream binaries: that silently ships a
#   binary without this fork's changes (the instant1..instant7 bug).
# - installs WiX Toolset 5.0.2 as a dotnet tool if `wix` is not on PATH
#   (v5 avoids the OSMF license gate introduced in WiX v6/v7)
# - stages pvz2.exe + instant launcher and runs: wix build PvZ2Native.wix4.wxs
#
# Inputs (env): PVZ2_EXE_FILE, OUT_MSI (default dist\PvZ2Native.msi).
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$ExeFile = if ($env:PVZ2_EXE_FILE) { $env:PVZ2_EXE_FILE } else { Join-Path $Root 'dist\upstream\pvz2.exe' }
if (-not (Test-Path $ExeFile)) {
    $Alt = Join-Path $Root 'build-win\pvz2native\Release\pvz2.exe'
    if (Test-Path $Alt) { $ExeFile = $Alt }
}
$OutMsi = if ($env:OUT_MSI) { $env:OUT_MSI } else { Join-Path $Root 'dist\PvZ2Native.msi' }

if (-not (Test-Path $ExeFile)) {
    throw "pvz2.exe not found (looked for $ExeFile). Compile from source first (see compile-ninja.bat / the build-windows CI job) and set PVZ2_EXE_FILE."
}

$Wix = Get-Command wix -ErrorAction SilentlyContinue
if (-not $Wix) {
    dotnet tool install --global wix --version 5.0.2
    $env:PATH = "$env:USERPROFILE\.dotnet\tools;$env:PATH"
    $Wix = Get-Command wix -ErrorAction Stop
}

$Stage = Join-Path $env:TEMP ('pvz2-msi-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $Stage | Out-Null
Copy-Item $ExeFile (Join-Path $Stage 'pvz2.exe')
Copy-Item (Join-Path $PSScriptRoot 'pvz2-instant.cmd') $Stage
Copy-Item (Join-Path $PSScriptRoot 'pvz2-instant.ps1') $Stage
Copy-Item (Join-Path $PSScriptRoot 'PvZ2Native.wix4.wxs') $Stage

New-Item -ItemType Directory -Force -Path (Split-Path $OutMsi) | Out-Null
Push-Location $Stage
try { & $Wix.Source build PvZ2Native.wix4.wxs -o $OutMsi } finally { Pop-Location }
if ($LASTEXITCODE -ne 0) { throw "wix build failed with exit code $LASTEXITCODE" }
Write-Host "built: $OutMsi"
