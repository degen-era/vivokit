Unicode True
RequestExecutionLevel user
SetCompressor /SOLID lzma

!include "MUI2.nsh"

!ifndef SRC_DIR
  !error "SRC_DIR define is required (run scripts/build-installer.ps1)"
!endif
!ifndef OUT_FILE
  !error "OUT_FILE define is required (run scripts/build-installer.ps1)"
!endif

!define APP_NAME "vivokit"
!define APP_DISPLAY "vivokit (vivo办公套件 7.2.1.0 精简版)"
!define APP_VERSION "7.2.1.0"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\vivokit"
!define APP_KEY "Software\vivokit"

Name "${APP_DISPLAY}"
OutFile "${OUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\vivokit"
InstallDirRegKey HKCU "${APP_KEY}" "InstallDir"
BrandingText "vivokit"

VIProductVersion "7.2.1.0"
VIAddVersionKey "ProductName" "vivokit"
VIAddVersionKey "FileDescription" "vivokit slim installer"
VIAddVersionKey "FileVersion" "7.2.1.0"
VIAddVersionKey "ProductVersion" "7.2.1.0"
VIAddVersionKey "LegalCopyright" "All Rights Reserved"

!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\pcsuite.exe"
!define MUI_FINISHPAGE_RUN_TEXT "运行 vivokit (pcsuite)"
!define MUI_FINISHPAGE_RUN_NOTCHECKED

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

Section "vivokit" SecMain
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  File /r "${SRC_DIR}\*.*"

  WriteUninstaller "$INSTDIR\uninstall-vivokit.exe"

  WriteRegStr HKCU "${APP_KEY}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${APP_KEY}" "Version" "${APP_VERSION}"

  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "${APP_DISPLAY}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "vivokit"
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\uninstall-vivokit.exe"'
  WriteRegStr HKCU "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\uninstall-vivokit.exe" /S'
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoRepair" 1

  CreateDirectory "$SMPROGRAMS\vivokit"
  CreateShortCut "$SMPROGRAMS\vivokit\vivokit.lnk" "$INSTDIR\pcsuite.exe"
  CreateShortCut "$SMPROGRAMS\vivokit\卸载 vivokit.lnk" "$INSTDIR\uninstall-vivokit.exe"
  CreateShortCut "$DESKTOP\vivokit.lnk" "$INSTDIR\pcsuite.exe"
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Delete "$DESKTOP\vivokit.lnk"
  Delete "$SMPROGRAMS\vivokit\vivokit.lnk"
  Delete "$SMPROGRAMS\vivokit\卸载 vivokit.lnk"
  RMDir "$SMPROGRAMS\vivokit"

  DeleteRegKey HKCU "${UNINST_KEY}"
  DeleteRegKey HKCU "${APP_KEY}"

  ; User data under %APPDATA%\pcsuite is intentionally preserved.
  RMDir /r "$INSTDIR"
SectionEnd
