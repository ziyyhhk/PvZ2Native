# build-msi.ps1 -- build PvZ2Native.msi on Windows (used by GitHub Actions
# windows-latest job; also runnable locally on Windows).
#
# - downloads upstream pvz2.exe if dist\upstream\pvz2.exe is missing
#   ($env:PVZ2_UPSTREAM_TAG, default v2026.10.24)
# - installs WiX Toolset 5.0.2 as a dotnet tool if `wix` is not on PATH
#   (v5 avoids the OSMF license gate introduced in WiX v6/v7)
# - stages pvz2.exe + instant launcher and runs: wix build PvZ2Native.wix4.wxs
#
# Inputs (env): PVZ2_EXE_FILE, OUT_MSI (default dist\PvZ2Native.msi).
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$Tag = if ($env:PVZ2_UPSTREAM_TAG) { $env:PVZ2_UPSTREAM_TAG } else { 'v2026.10.24' }
$ExeFile = if ($env:PVZ2_EXE_FILE) { $env:PVZ2_EXE_FILE } else { Join-Path $Root 'dist\upstream\pvz2.exe' }
$OutMsi = if ($env:OUT_MSI) { $env:OUT_MSI } else { Join-Path $Root 'dist\PvZ2Native.msi' }

if (-not (Test-Path $ExeFile)) {
    New-Item -ItemType Directory -Force -Path (Split-Path $ExeFile) | Out-Null
    $Zip = Join-Path $env:TEMP 'pvz2-windows.zip'
    Invoke-WebRequest -Uri "https://github.com/ea192000/PvZ2Native/releases/download/$Tag/PvZ2Native-v4.5.2-Windows.zip" -OutFile $Zip
    $Tmp = Join-Path $env:TEMP ('pvz2-win-' + [guid]::NewGuid().ToString('N'))
    Expand-Archive $Zip $Tmp -Force
    $Hit = Get-ChildItem $Tmp -Recurse -File -Filter 'pvz2.exe' | Select-Object -First 1
    if (-not $Hit) { throw 'pvz2.exe not found in upstream Windows zip' }
    Copy-Item $Hit.FullName $ExeFile -Force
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
