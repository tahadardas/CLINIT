Unicode true
RequestExecutionLevel user
SetCompressor /SOLID zlib
CRCCheck on
SetDateSave on
SetOverwrite on
AllowSkipFiles off
ManifestDPIAware true

!ifndef APP_VERSION
  !error "APP_VERSION is required"
!endif
!ifndef APP_NUMERIC_VERSION
  !error "APP_NUMERIC_VERSION is required"
!endif
!ifndef BUILD_DIR
  !error "BUILD_DIR is required"
!endif

!define APP_NAME "Medical ID"
!define APP_PUBLISHER "Medical ID"
!define APP_EXE "clinit.exe"
!define APP_REGISTRY_KEY "Software\Medical ID"
!define UNINSTALL_REGISTRY_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Medical ID"
!define OUTPUT_DIR "${__FILEDIR__}\..\..\artifacts\release"

!if /FileExists "${BUILD_DIR}\${APP_EXE}"
!else
  !error "Windows release build was not found at BUILD_DIR"
!endif

Name "${APP_NAME}"
OutFile "${OUTPUT_DIR}\Medical-ID-${APP_VERSION}-windows-x64-setup.exe"
InstallDir "$LOCALAPPDATA\Programs\Medical ID"
InstallDirRegKey HKCU "${APP_REGISTRY_KEY}" "InstallLocation"
Icon "${__FILEDIR__}\..\..\windows\runner\resources\app_icon.ico"
UninstallIcon "${__FILEDIR__}\..\..\windows\runner\resources\app_icon.ico"
BrandingText "Medical ID — إدارة العيادات الطبية"

VIProductVersion "${APP_NUMERIC_VERSION}"
VIAddVersionKey /LANG=1033 "ProductName" "${APP_NAME}"
VIAddVersionKey /LANG=1033 "CompanyName" "${APP_PUBLISHER}"
VIAddVersionKey /LANG=1033 "FileDescription" "Medical ID Windows Installer"
VIAddVersionKey /LANG=1033 "FileVersion" "${APP_VERSION}"
VIAddVersionKey /LANG=1033 "ProductVersion" "${APP_VERSION}"
VIAddVersionKey /LANG=1033 "LegalCopyright" "Copyright (C) 2026 Medical ID"

!include "MUI2.nsh"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "تشغيل Medical ID"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "Arabic"
!insertmacro MUI_LANGUAGE "English"

!ifdef SIGN_WINDOWS
  !ifndef SIGN_SCRIPT
    !error "SIGN_SCRIPT is required when SIGN_WINDOWS is enabled"
  !endif
  !uninstfinalize 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${SIGN_SCRIPT}" "%1" "Medical ID Uninstaller"'
  !finalize 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${SIGN_SCRIPT}" "%1" "Medical ID Installer"'
!endif

Section "Medical ID" SEC_APPLICATION
  SectionIn RO
  SetShellVarContext current
  SetRegView 64
  SetOutPath "$INSTDIR"
  File /r "${BUILD_DIR}\*.*"

  WriteUninstaller "$INSTDIR\uninstall.exe"
  WriteRegStr HKCU "${APP_REGISTRY_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_REGISTRY_KEY}" "DisplayName" "${APP_NAME}"
  WriteRegStr HKCU "${UNINSTALL_REGISTRY_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${UNINSTALL_REGISTRY_KEY}" "Publisher" "${APP_PUBLISHER}"
  WriteRegStr HKCU "${UNINSTALL_REGISTRY_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_REGISTRY_KEY}" "DisplayIcon" "$INSTDIR\${APP_EXE}"
  WriteRegStr HKCU "${UNINSTALL_REGISTRY_KEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegDWORD HKCU "${UNINSTALL_REGISTRY_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_REGISTRY_KEY}" "NoRepair" 1

  CreateDirectory "$SMPROGRAMS\Medical ID"
  CreateShortcut "$SMPROGRAMS\Medical ID\Medical ID.lnk" "$INSTDIR\${APP_EXE}"
  CreateShortcut "$SMPROGRAMS\Medical ID\إلغاء تثبيت Medical ID.lnk" "$INSTDIR\uninstall.exe"
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  SetRegView 64

  Delete "$SMPROGRAMS\Medical ID\Medical ID.lnk"
  Delete "$SMPROGRAMS\Medical ID\إلغاء تثبيت Medical ID.lnk"
  RMDir "$SMPROGRAMS\Medical ID"
  DeleteRegKey HKCU "${UNINSTALL_REGISTRY_KEY}"
  DeleteRegKey HKCU "${APP_REGISTRY_KEY}"

  # Only application binaries are removed. Patient databases, encrypted
  # clinical files, recovery material, and backups outside $INSTDIR are preserved.
  RMDir /r "$INSTDIR"
SectionEnd

