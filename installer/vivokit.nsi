Unicode True
RequestExecutionLevel admin
SetCompressor /SOLID lzma

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "x64.nsh"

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
InstallDir "$PROGRAMFILES64\vivokit"
InstallDirRegKey HKLM "${APP_KEY}" "InstallDir"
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

!ifdef SIGN_SCRIPT
  !uninstfinalize '"${SIGN_POWERSHELL}" -NoProfile -ExecutionPolicy Bypass -File "${SIGN_SCRIPT}" -File "%1"'
!endif

Function AddFirewallRules
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=vdfsServer'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall add rule name=vdfsServer dir=in action=allow program="$INSTDIR\vdfs\vdfsServer.exe" enable=yes'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=pcsuite'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall add rule name=pcsuite dir=in action=allow protocol=tcp localport=9199'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=vivoesService_x64'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall add rule name=vivoesService_x64 dir=in action=allow program="$INSTDIR\vivoesService\x64\vivoesService_x64.exe" enable=yes'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=vivoesService_x86'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall add rule name=vivoesService_x86 dir=in action=allow program="$INSTDIR\vivoesService\win32\vivoesService.exe" enable=yes'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=adb41'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall add rule name=adb41 dir=in action=allow program="$INSTDIR\adb_41\adb.exe" enable=yes'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=adb'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall add rule name=adb dir=in action=allow program="$INSTDIR\adb\adb.exe" enable=yes'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=vivorelay'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall add rule name=vivorelay dir=in action=allow program="$INSTDIR\vivorelay\vivorelay.exe" enable=yes'
FunctionEnd

Function un.RemoveFirewallRules
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=vdfsServer'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=pcsuite'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=vivoesService_x64'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=vivoesService_x86'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=adb41'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=adb'
  nsExec::ExecToLog 'netsh.exe advfirewall firewall delete rule name=vivorelay'
FunctionEnd

Function RegisterShellExtensions
  ${If} ${RunningX64}
    ${If} ${FileExists} "$INSTDIR\drivers\plugins\vivoShellExtensionx64.dll"
      nsExec::ExecToLog '"$WINDIR\Sysnative\regsvr32.exe" /s "$INSTDIR\drivers\plugins\vivoShellExtensionx64.dll"'
    ${EndIf}
  ${EndIf}
  ${If} ${FileExists} "$INSTDIR\drivers\plugins\vivoShellExtensionx86.dll"
    ${If} ${RunningX64}
      nsExec::ExecToLog '"$WINDIR\Sysnative\regsvr32.exe" /s "$INSTDIR\drivers\plugins\vivoShellExtensionx86.dll"'
    ${Else}
      nsExec::ExecToLog '"$WINDIR\System32\regsvr32.exe" /s "$INSTDIR\drivers\plugins\vivoShellExtensionx86.dll"'
    ${EndIf}
  ${EndIf}
FunctionEnd

Function un.UnregisterShellExtensions
  ${If} ${RunningX64}
    ${If} ${FileExists} "$INSTDIR\drivers\plugins\vivoShellExtensionx64.dll"
      nsExec::ExecToLog '"$WINDIR\Sysnative\regsvr32.exe" /s /u "$INSTDIR\drivers\plugins\vivoShellExtensionx64.dll"'
    ${EndIf}
  ${EndIf}
  ${If} ${FileExists} "$INSTDIR\drivers\plugins\vivoShellExtensionx86.dll"
    ${If} ${RunningX64}
      nsExec::ExecToLog '"$WINDIR\Sysnative\regsvr32.exe" /s /u "$INSTDIR\drivers\plugins\vivoShellExtensionx86.dll"'
    ${Else}
      nsExec::ExecToLog '"$WINDIR\System32\regsvr32.exe" /s /u "$INSTDIR\drivers\plugins\vivoShellExtensionx86.dll"'
    ${EndIf}
  ${EndIf}
FunctionEnd

Section "vivokit" SecMain
  SetRegView 64
  SetShellVarContext all
  SetOutPath "$INSTDIR"
  File /r "${SRC_DIR}\*.*"

  WriteUninstaller "$INSTDIR\uninstall-vivokit.exe"

  WriteRegStr HKLM "${APP_KEY}" "InstallDir" "$INSTDIR"
  WriteRegStr HKLM "${APP_KEY}" "Version" "${APP_VERSION}"

  WriteRegStr HKLM "${UNINST_KEY}" "DisplayName" "${APP_DISPLAY}"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKLM "${UNINST_KEY}" "Publisher" "vivokit"
  WriteRegStr HKLM "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${UNINST_KEY}" "UninstallString" '"$INSTDIR\uninstall-vivokit.exe"'
  WriteRegStr HKLM "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\uninstall-vivokit.exe" /S'
  WriteRegDWORD HKLM "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINST_KEY}" "NoRepair" 1

  CreateDirectory "$SMPROGRAMS\vivokit"
  CreateShortCut "$SMPROGRAMS\vivokit\vivokit.lnk" "$INSTDIR\pcsuite.exe"
  CreateShortCut "$SMPROGRAMS\vivokit\卸载 vivokit.lnk" "$INSTDIR\uninstall-vivokit.exe"
  CreateShortCut "$DESKTOP\vivokit.lnk" "$INSTDIR\pcsuite.exe"

  ; Restore original install flow (drivers / services / shell extensions / firewall).
  DetailPrint "Running pcsuite_.exe preinstall..."
  nsExec::ExecToLog '"$INSTDIR\pcsuite_.exe" preinstall'
  DetailPrint "Registering shell extensions..."
  Call RegisterShellExtensions
  DetailPrint "Running pcsuite_.exe installDrive..."
  nsExec::ExecToLog '"$INSTDIR\pcsuite_.exe" installDrive'
  DetailPrint "Configuring firewall rules..."
  Call AddFirewallRules
  DetailPrint "Running pcsuite_.exe postinstall..."
  nsExec::ExecToLog '"$INSTDIR\pcsuite_.exe" postinstall'
  DetailPrint "Repairing services..."
  nsExec::ExecToLog '"$INSTDIR\pcsuite_.exe" repairService'
SectionEnd

Section "Uninstall"
  SetRegView 64
  SetShellVarContext all

  nsExec::ExecToLog 'taskkill.exe /F /IM pcsuite.exe /T'
  Call un.UnregisterShellExtensions
  Call un.RemoveFirewallRules

  ; Unregister vivoesService (both architectures if present).
  ${If} ${FileExists} "$INSTDIR\vivoesService\x64\vivoesService_x64.exe"
    nsExec::ExecToLog '"$INSTDIR\vivoesService\x64\vivoesService_x64.exe" /UnregServer'
  ${EndIf}
  ${If} ${FileExists} "$INSTDIR\vivoesService\win32\vivoesService.exe"
    nsExec::ExecToLog '"$INSTDIR\vivoesService\win32\vivoesService.exe" /UnregServer'
  ${EndIf}
  nsExec::ExecToLog 'net.exe stop "vivoesService"'
  nsExec::ExecToLog 'sc.exe delete "vivoesService"'

  Delete "$DESKTOP\vivokit.lnk"
  Delete "$SMPROGRAMS\vivokit\vivokit.lnk"
  Delete "$SMPROGRAMS\vivokit\卸载 vivokit.lnk"
  RMDir "$SMPROGRAMS\vivokit"

  DeleteRegKey HKLM "${UNINST_KEY}"
  DeleteRegKey HKLM "${APP_KEY}"

  ; User data under %APPDATA%\pcsuite is intentionally preserved.
  RMDir /r "$INSTDIR"
SectionEnd
