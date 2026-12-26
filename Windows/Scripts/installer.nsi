Unicode true
!include "MUI2.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
!ifndef ARCH
!define ARCH "x64"
!endif
!if "${ARCH}" == "universal"
!ifndef PAYLOAD_X64
!error "Pass /DPAYLOAD_X64 and /DPAYLOAD_ARM64 for a universal installer"
!endif
!ifndef PAYLOAD_ARM64
!error "Pass /DPAYLOAD_ARM64 for a universal installer"
!endif
!else
!ifndef PAYLOAD
!error "Pass /DPAYLOAD=/absolute/path/to/publish"
!endif
!endif
!define PRODUCT "Looppix Meter"
!define VERSION "0.9.5"
!if "${ARCH}" == "universal"
Name "${PRODUCT} ${VERSION} Windows 通用测试版"
OutFile "..\..\dist\Looppix-Meter-${VERSION}-beta-windows-Setup.exe"
!define MUI_WELCOMEPAGE_TEXT "安装程序会自动识别 Intel/AMD（x64）或 ARM64 电脑，并安装对应版本。无需选择处理器类型，也无需下载额外组件。$\r$\n$\r$\n安装前请退出正在运行的 Looppix Meter。"
!else
Name "${PRODUCT} ${VERSION} (${ARCH}) 测试版"
OutFile "..\..\dist\Looppix-Meter-${VERSION}-beta-windows-${ARCH}-Setup.exe"
!endif
Var MeterArch
InstallDir "$LOCALAPPDATA\Programs\Looppix Meter"
InstallDirRegKey HKCU "Software\Looppix\Meter" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 32
VIProductVersion "0.9.5.16"
VIAddVersionKey /LANG=2052 "ProductName" "Looppix Meter"
VIAddVersionKey /LANG=2052 "FileDescription" "Looppix Meter Windows 测试版安装程序"
VIAddVersionKey /LANG=2052 "FileVersion" "0.9.5.16"
VIAddVersionKey /LANG=2052 "LegalCopyright" "© 2026 LOOPPIX STUDIO"
!define MUI_ABORTWARNING
!define MUI_ICON "..\Assets\app.ico"
!define MUI_UNICON "..\Assets\app.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\LooppixMeter.exe"
!define MUI_FINISHPAGE_RUN_TEXT "启动 Looppix Meter（图标出现在系统托盘）"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
Function .onInit
  ${IfNot} ${AtLeastWin10}
    MessageBox MB_ICONSTOP "需要 Windows 10 或 Windows 11（推荐）。"
    SetErrorLevel 2
    Abort
  ${EndIf}
!if "${ARCH}" == "universal"
  ; Query the OS native architecture, not this 32-bit installer's process type.
  ${If} ${IsNativeARM64}
    StrCpy $MeterArch "arm64"
  ${ElseIf} ${IsNativeAMD64}
    StrCpy $MeterArch "x64"
  ${Else}
    MessageBox MB_ICONSTOP "本软件支持 x64（Intel/AMD）和 ARM64 Windows，不支持 32 位 Windows。"
    SetErrorLevel 2
    Abort
  ${EndIf}
!else
  StrCpy $MeterArch "${ARCH}"
!if "${ARCH}" == "arm64"
  ${IfNot} ${IsNativeARM64}
!else
  ${IfNot} ${IsNativeAMD64}
!endif
    MessageBox MB_ICONSTOP "当前安装包与这台电脑的处理器不匹配，请使用 Windows 通用安装包。"
    SetErrorLevel 2
    Abort
  ${EndIf}
!endif
FunctionEnd
Section "Looppix Meter"
  ; A running copy locks its files. Do not kill unrelated user processes.
  ReadEnvStr $1 "USERNAME"
  System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w "Local\LooppixMeter-$1") p.r0'
  ${If} $0 P<> 0
    System::Call 'kernel32::CloseHandle(p r0)'
    MessageBox MB_ICONEXCLAMATION "请先从系统托盘退出 Looppix Meter，再进行安装或更新。"
    Abort
  ${EndIf}
  SetOutPath "$INSTDIR"
!if "${ARCH}" == "universal"
  ${If} $MeterArch == "arm64"
    DetailPrint "已识别 ARM64，正在安装对应程序…"
    File /r "${PAYLOAD_ARM64}\*.*"
  ${ElseIf} $MeterArch == "x64"
    DetailPrint "已识别 Intel/AMD x64，正在安装对应程序…"
    File /r "${PAYLOAD_X64}\*.*"
  ${Else}
    SetErrorLevel 2
    Abort
  ${EndIf}
!else
  File /r "${PAYLOAD}\*.*"
!endif
  File /oname=使用说明.md "..\README.md"
  File /oname=隐私说明.md "..\Docs\隐私说明.md"
  ; Only migrate a Run command written by the previous registered installation.
  ReadRegStr $2 HKCU "Software\Looppix\Meter" "InstallDir"
  ReadRegStr $3 HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "LooppixMeter"
  StrCmp $2 "" +3
  StrCmp $3 '$\"$2\LooppixMeter.exe$\"' 0 +2
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "LooppixMeter" '$\"$INSTDIR\LooppixMeter.exe$\"'
  WriteRegStr HKCU "Software\Looppix\Meter" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "Software\Looppix\Meter" "Architecture" "$MeterArch"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter" "DisplayName" "Looppix Meter"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter" "Publisher" "LOOPPIX STUDIO"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter" "DisplayIcon" "$INSTDIR\LooppixMeter.exe"
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter" "NoRepair" 1
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\Looppix Meter"
  CreateShortcut "$SMPROGRAMS\Looppix Meter\Looppix Meter.lnk" "$INSTDIR\LooppixMeter.exe"
  CreateShortcut "$SMPROGRAMS\Looppix Meter\卸载.lnk" "$INSTDIR\Uninstall.exe"
SectionEnd
Function un.onInit
  ReadEnvStr $1 "USERNAME"
  System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w "Local\LooppixMeter-$1") p.r0'
  ${If} $0 P<> 0
    System::Call 'kernel32::CloseHandle(p r0)'
    MessageBox MB_ICONEXCLAMATION "请先从系统托盘退出 Looppix Meter，再卸载。"
    Abort
  ${EndIf}
FunctionEnd
Section "Uninstall"
  MessageBox MB_OKCANCEL "卸载前请先从托盘退出 Looppix Meter。设置与统计缓存会保留。" IDOK +2
  Abort
  ; A later installation can own any of these entries independently.
  ReadRegStr $3 HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "LooppixMeter"
  StrCmp $3 '$\"$INSTDIR\LooppixMeter.exe$\"' 0 +2
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "LooppixMeter"
  ReadRegStr $2 HKCU "Software\Looppix\Meter" "InstallDir"
  StrCmp $2 "$INSTDIR" 0 +2
  DeleteRegKey HKCU "Software\Looppix\Meter"
  ReadRegStr $3 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter" "UninstallString"
  StrCmp $3 '$\"$INSTDIR\Uninstall.exe$\"' 0 keepShortcuts
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter"
  Delete "$SMPROGRAMS\Looppix Meter\Looppix Meter.lnk"
  Delete "$SMPROGRAMS\Looppix Meter\卸载.lnk"
  RMDir "$SMPROGRAMS\Looppix Meter"
keepShortcuts:
  ; Remove only files shipped by this product, never user documents or settings.
  !include "uninstall-files-${ARCH}.nsh"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
