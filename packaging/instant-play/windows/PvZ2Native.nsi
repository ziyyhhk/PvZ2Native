; PvZ2Native.nsi -- NSIS installer (per-user, instant play) -> PvZ2Native-Setup.exe
; Installs pvz2.exe + instant launcher to %LOCALAPPDATA%\PvZ2Native\app.
; Game files (libPVZ2.so/data.obb) are fetched on first launch by
; pvz2-instant.ps1 -- they are NOT embedded in this installer.
; Build (Linux cross):  makensis windows/PvZ2Native.nsi
; Build (Windows):      makensis PvZ2Native.nsi
; Expects pvz2.exe next to this script (dist/windows/pvz2.exe) or a built
; upstream exe staged by build-installers.sh.

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"

Name "PvZ2Native (instant play)"
OutFile "..\..\dist\PvZ2Native-Setup.exe"
InstallDir "$LOCALAPPDATA\PvZ2Native\app"
RequestExecutionLevel user
SetCompressor /SOLID lzma

!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "PvZ2Native" SecMain
    SetOutPath "$INSTDIR"
    File "pvz2.exe"
    File "pvz2-instant.cmd"
    File "pvz2-instant.ps1"

    ; Optional PRIVATE payload staged by build-installers.sh (never in a
    ; public build): game-payload\libPVZ2.so + game-payload\data.obb
    !if /FileExists "game-payload\libPVZ2.so"
        SetOutPath "$INSTDIR\game-payload"
        File "game-payload\libPVZ2.so"
        File "game-payload\data.obb"
        SetOutPath "$INSTDIR"
    !endif

    CreateDirectory "$SMPROGRAMS\PvZ2Native"
    CreateShortCut "$SMPROGRAMS\PvZ2Native\Plants vs. Zombies 2.lnk" \
        "$INSTDIR\pvz2-instant.cmd" "" "$INSTDIR\pvz2.exe" 0

    WriteUninstaller "$INSTDIR\uninstall.exe"
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\PvZ2Native" \
        "DisplayName" "PvZ2Native (instant play)"
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\PvZ2Native" \
        "UninstallString" '"$INSTDIR\uninstall.exe"'
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\PvZ2Native" \
        "DisplayIcon" "$INSTDIR\pvz2.exe"
SectionEnd

Section "Uninstall"
    Delete "$INSTDIR\pvz2.exe"
    Delete "$INSTDIR\pvz2-instant.cmd"
    Delete "$INSTDIR\pvz2-instant.ps1"
    Delete "$INSTDIR\uninstall.exe"
    RMDir /r "$INSTDIR\game-payload"
    RMDir "$INSTDIR"
    Delete "$SMPROGRAMS\PvZ2Native\Plants vs. Zombies 2.lnk"
    RMDir "$SMPROGRAMS\PvZ2Native"
    DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\PvZ2Native"
SectionEnd
