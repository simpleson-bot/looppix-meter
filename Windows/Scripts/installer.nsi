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
Name "${PRODUCT}"
Caption "$(SETUP_CAPTION)"
UninstallCaption "$(UNINSTALL_CAPTION)"
!if "${ARCH}" == "universal"
OutFile "..\..\dist\Looppix-Meter-${VERSION}-beta-windows-Setup.exe"
!else
OutFile "..\..\dist\Looppix-Meter-${VERSION}-beta-windows-${ARCH}-Setup.exe"
!endif
Var MeterArch
InstallDir "$LOCALAPPDATA\Programs\Looppix Meter"
InstallDirRegKey HKCU "Software\Looppix\Meter" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 32
!define MUI_ABORTWARNING
!define MUI_ABORTWARNING_TEXT "$(ABORT_TEXT)"
!define MUI_ICON "..\Assets\app.ico"
!define MUI_UNICON "..\Assets\app.ico"

!define MUI_WELCOMEPAGE_TITLE "$(WELCOME_TITLE)"
!define MUI_WELCOMEPAGE_TEXT "$(WELCOME_TEXT)"
!insertmacro MUI_PAGE_WELCOME

!define MUI_PAGE_HEADER_TEXT "$(DIR_TITLE)"
!define MUI_PAGE_HEADER_SUBTEXT "$(DIR_SUBTITLE)"
!define MUI_DIRECTORYPAGE_TEXT_TOP "$(DIR_TEXT_TOP)"
!define MUI_DIRECTORYPAGE_TEXT_DESTINATION "$(DIR_DEST)"
!insertmacro MUI_PAGE_DIRECTORY

!define MUI_PAGE_HEADER_TEXT "$(INST_TITLE)"
!define MUI_PAGE_HEADER_SUBTEXT "$(INST_SUBTITLE)"
!define MUI_INSTFILESPAGE_FINISHHEADER_TEXT "$(INST_FINISH_TITLE)"
!define MUI_INSTFILESPAGE_FINISHHEADER_SUBTEXT "$(INST_FINISH_SUBTITLE)"
!define MUI_INSTFILESPAGE_ABORTHEADER_TEXT "$(INST_ABORT_TITLE)"
!define MUI_INSTFILESPAGE_ABORTHEADER_SUBTEXT "$(INST_ABORT_SUBTITLE)"
!insertmacro MUI_PAGE_INSTFILES

!define MUI_FINISHPAGE_TITLE "$(FINISH_TITLE)"
!define MUI_FINISHPAGE_TEXT "$(FINISH_TEXT)"
!define MUI_FINISHPAGE_RUN "$INSTDIR\LooppixMeter.exe"
!define MUI_FINISHPAGE_RUN_TEXT "$(FINISH_RUN_TEXT)"
!insertmacro MUI_PAGE_FINISH

!define MUI_PAGE_HEADER_TEXT "$(UNCONFIRM_TITLE)"
!define MUI_PAGE_HEADER_SUBTEXT "$(UNCONFIRM_SUBTITLE)"
!define MUI_UNCONFIRMPAGE_TEXT_TOP "$(UNCONFIRM_TEXT)"
!insertmacro MUI_UNPAGE_CONFIRM

!ifdef MUI_INSTFILESPAGE_ABORTHEADER_TEXT
!undef MUI_INSTFILESPAGE_ABORTHEADER_TEXT
!endif
!ifdef MUI_INSTFILESPAGE_ABORTHEADER_SUBTEXT
!undef MUI_INSTFILESPAGE_ABORTHEADER_SUBTEXT
!endif
!define MUI_PAGE_HEADER_TEXT "$(UNINST_TITLE)"
!define MUI_PAGE_HEADER_SUBTEXT "$(UNINST_SUBTITLE)"
!define MUI_INSTFILESPAGE_FINISHHEADER_TEXT "$(UNINST_FINISH_TITLE)"
!define MUI_INSTFILESPAGE_FINISHHEADER_SUBTEXT "$(UNINST_FINISH_SUBTITLE)"
!define MUI_INSTFILESPAGE_ABORTHEADER_TEXT "$(UNINST_ABORT_TITLE)"
!define MUI_INSTFILESPAGE_ABORTHEADER_SUBTEXT "$(UNINST_ABORT_SUBTITLE)"
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "TradChinese"

VIProductVersion "${VERSION}.${BUILD}"
VIAddVersionKey /LANG=${LANG_ENGLISH} "ProductName" "Looppix Meter"
VIAddVersionKey /LANG=${LANG_ENGLISH} "FileDescription" "Looppix Meter Windows Beta Setup"
VIAddVersionKey /LANG=${LANG_ENGLISH} "FileVersion" "${VERSION}.${BUILD}"
VIAddVersionKey /LANG=${LANG_ENGLISH} "LegalCopyright" "© 2026 LOOPPIX STUDIO"

; --- Simplified Chinese (zh-Hans) ---
!if "${ARCH}" == "universal"
LangString SETUP_CAPTION ${LANG_SIMPCHINESE} "${PRODUCT} ${VERSION} Windows 通用测试版 安装"
LangString WELCOME_TITLE ${LANG_SIMPCHINESE} "欢迎安装 ${PRODUCT} ${VERSION} Windows 通用测试版"
LangString WELCOME_TEXT ${LANG_SIMPCHINESE} "安装程序会自动识别 Intel/AMD（x64）或 ARM64 电脑，并安装对应版本。无需选择处理器类型，也无需下载额外组件。$\r$\n$\r$\n安装前请退出正在运行的 Looppix Meter。"
!else
LangString SETUP_CAPTION ${LANG_SIMPCHINESE} "${PRODUCT} ${VERSION} (${ARCH}) 测试版 安装"
LangString WELCOME_TITLE ${LANG_SIMPCHINESE} "欢迎安装 ${PRODUCT} ${VERSION} (${ARCH}) 测试版"
LangString WELCOME_TEXT ${LANG_SIMPCHINESE} "本向导将安装 ${PRODUCT} ${VERSION} (${ARCH}) 测试版。$\r$\n$\r$\n安装前请退出正在运行的 Looppix Meter。"
!endif
LangString UNINSTALL_CAPTION ${LANG_SIMPCHINESE} "${PRODUCT} 卸载"
LangString DIR_TITLE ${LANG_SIMPCHINESE} "选择安装位置"
LangString DIR_SUBTITLE ${LANG_SIMPCHINESE} "选择 ${PRODUCT} 的安装文件夹。"
LangString DIR_TEXT_TOP ${LANG_SIMPCHINESE} "安装程序将把 ${PRODUCT} 安装在下列文件夹。要安装到不同文件夹，请点击“浏览”并选择其他文件夹。"
LangString DIR_DEST ${LANG_SIMPCHINESE} "目标文件夹"
LangString INST_TITLE ${LANG_SIMPCHINESE} "正在安装"
LangString INST_SUBTITLE ${LANG_SIMPCHINESE} "正在安装 ${PRODUCT}，请稍候。"
LangString INST_FINISH_TITLE ${LANG_SIMPCHINESE} "安装完成"
LangString INST_FINISH_SUBTITLE ${LANG_SIMPCHINESE} "安装已成功完成。"
LangString INST_ABORT_TITLE ${LANG_SIMPCHINESE} "安装已中止"
LangString INST_ABORT_SUBTITLE ${LANG_SIMPCHINESE} "安装没有完成。"
LangString FINISH_TITLE ${LANG_SIMPCHINESE} "已完成 ${PRODUCT} 安装"
LangString FINISH_TEXT ${LANG_SIMPCHINESE} "${PRODUCT} 已安装到这台电脑。$\r$\n点击“完成”关闭安装程序。"
LangString FINISH_RUN_TEXT ${LANG_SIMPCHINESE} "启动 Looppix Meter（图标出现在系统托盘）"
LangString ABORT_TEXT ${LANG_SIMPCHINESE} "确定要退出 ${PRODUCT} 安装程序吗？"
LangString UNCONFIRM_TITLE ${LANG_SIMPCHINESE} "卸载 ${PRODUCT}"
LangString UNCONFIRM_SUBTITLE ${LANG_SIMPCHINESE} "从这台电脑卸载 ${PRODUCT}。"
LangString UNCONFIRM_TEXT ${LANG_SIMPCHINESE} "将从以下文件夹卸载 ${PRODUCT}。设置与统计缓存会保留。"
LangString UNINST_TITLE ${LANG_SIMPCHINESE} "正在卸载"
LangString UNINST_SUBTITLE ${LANG_SIMPCHINESE} "正在卸载 ${PRODUCT}，请稍候。"
LangString UNINST_FINISH_TITLE ${LANG_SIMPCHINESE} "卸载完成"
LangString UNINST_FINISH_SUBTITLE ${LANG_SIMPCHINESE} "已从这台电脑卸载 ${PRODUCT}。"
LangString UNINST_ABORT_TITLE ${LANG_SIMPCHINESE} "卸载已中止"
LangString UNINST_ABORT_SUBTITLE ${LANG_SIMPCHINESE} "卸载没有完成。"
LangString MSG_NEED_WIN10 ${LANG_SIMPCHINESE} "需要 Windows 10 或 Windows 11（推荐）。"
LangString MSG_UNSUPPORTED_32BIT ${LANG_SIMPCHINESE} "本软件支持 x64（Intel/AMD）和 ARM64 Windows，不支持 32 位 Windows。"
LangString MSG_WRONG_ARCH ${LANG_SIMPCHINESE} "当前安装包与这台电脑的处理器不匹配，请使用 Windows 通用安装包。"
LangString MSG_QUIT_BEFORE_INSTALL ${LANG_SIMPCHINESE} "请先从系统托盘退出 Looppix Meter，再进行安装或更新。"
LangString DETAIL_ARM64 ${LANG_SIMPCHINESE} "已识别 ARM64，正在安装对应程序…"
LangString DETAIL_X64 ${LANG_SIMPCHINESE} "已识别 Intel/AMD x64，正在安装对应程序…"
LangString MSG_QUIT_BEFORE_UNINSTALL ${LANG_SIMPCHINESE} "请先从系统托盘退出 Looppix Meter，再卸载。"
LangString MSG_UNINSTALL_CONFIRM ${LANG_SIMPCHINESE} "卸载前请先从托盘退出 Looppix Meter。设置与统计缓存会保留。"
LangString SHORTCUT_UNINSTALL ${LANG_SIMPCHINESE} "卸载"

; --- Traditional Chinese, Hong Kong (zh-Hant) ---
!if "${ARCH}" == "universal"
LangString SETUP_CAPTION ${LANG_TRADCHINESE} "${PRODUCT} ${VERSION} Windows 通用測試版 安裝"
LangString WELCOME_TITLE ${LANG_TRADCHINESE} "歡迎安裝 ${PRODUCT} ${VERSION} Windows 通用測試版"
LangString WELCOME_TEXT ${LANG_TRADCHINESE} "安裝程式會自動識別 Intel/AMD（x64）或 ARM64 電腦，並安裝對應版本。無需選擇處理器類型，亦無需下載額外組件。$\r$\n$\r$\n安裝前請先退出正在執行的 Looppix Meter。"
!else
LangString SETUP_CAPTION ${LANG_TRADCHINESE} "${PRODUCT} ${VERSION} (${ARCH}) 測試版 安裝"
LangString WELCOME_TITLE ${LANG_TRADCHINESE} "歡迎安裝 ${PRODUCT} ${VERSION} (${ARCH}) 測試版"
LangString WELCOME_TEXT ${LANG_TRADCHINESE} "安裝程式會為你安裝 ${PRODUCT} ${VERSION} (${ARCH}) 測試版。$\r$\n$\r$\n安裝前請先退出正在執行的 Looppix Meter。"
!endif
LangString UNINSTALL_CAPTION ${LANG_TRADCHINESE} "${PRODUCT} 解除安裝"
LangString DIR_TITLE ${LANG_TRADCHINESE} "選擇安裝位置"
LangString DIR_SUBTITLE ${LANG_TRADCHINESE} "選擇 ${PRODUCT} 的安裝資料夾。"
LangString DIR_TEXT_TOP ${LANG_TRADCHINESE} "安裝程式會將 ${PRODUCT} 安裝至以下資料夾。如需安裝至其他位置，請按「瀏覽」選擇其他資料夾。"
LangString DIR_DEST ${LANG_TRADCHINESE} "目標資料夾"
LangString INST_TITLE ${LANG_TRADCHINESE} "正在安裝"
LangString INST_SUBTITLE ${LANG_TRADCHINESE} "正在安裝 ${PRODUCT}，請稍候。"
LangString INST_FINISH_TITLE ${LANG_TRADCHINESE} "安裝完成"
LangString INST_FINISH_SUBTITLE ${LANG_TRADCHINESE} "安裝已成功完成。"
LangString INST_ABORT_TITLE ${LANG_TRADCHINESE} "已中止安裝"
LangString INST_ABORT_SUBTITLE ${LANG_TRADCHINESE} "安裝並未完成。"
LangString FINISH_TITLE ${LANG_TRADCHINESE} "已完成安裝 ${PRODUCT}"
LangString FINISH_TEXT ${LANG_TRADCHINESE} "${PRODUCT} 已安裝至這部電腦。$\r$\n按「完成」關閉安裝程式。"
LangString FINISH_RUN_TEXT ${LANG_TRADCHINESE} "啟動 Looppix Meter（圖示會出現在系統匣）"
LangString ABORT_TEXT ${LANG_TRADCHINESE} "確定要結束 ${PRODUCT} 安裝程式嗎？"
LangString UNCONFIRM_TITLE ${LANG_TRADCHINESE} "解除安裝 ${PRODUCT}"
LangString UNCONFIRM_SUBTITLE ${LANG_TRADCHINESE} "從這部電腦解除安裝 ${PRODUCT}。"
LangString UNCONFIRM_TEXT ${LANG_TRADCHINESE} "將會從以下資料夾解除安裝 ${PRODUCT}。設定與統計快取將會保留。"
LangString UNINST_TITLE ${LANG_TRADCHINESE} "正在解除安裝"
LangString UNINST_SUBTITLE ${LANG_TRADCHINESE} "正在解除安裝 ${PRODUCT}，請稍候。"
LangString UNINST_FINISH_TITLE ${LANG_TRADCHINESE} "解除安裝完成"
LangString UNINST_FINISH_SUBTITLE ${LANG_TRADCHINESE} "已從這部電腦解除安裝 ${PRODUCT}。"
LangString UNINST_ABORT_TITLE ${LANG_TRADCHINESE} "已中止解除安裝"
LangString UNINST_ABORT_SUBTITLE ${LANG_TRADCHINESE} "解除安裝並未完成。"
LangString MSG_NEED_WIN10 ${LANG_TRADCHINESE} "需要 Windows 10 或 Windows 11（建議）。"
LangString MSG_UNSUPPORTED_32BIT ${LANG_TRADCHINESE} "本軟件支援 x64（Intel/AMD）及 ARM64 Windows，不支援 32 位元 Windows。"
LangString MSG_WRONG_ARCH ${LANG_TRADCHINESE} "此安裝程式與這部電腦的處理器不符，請使用 Windows 通用安裝程式。"
LangString MSG_QUIT_BEFORE_INSTALL ${LANG_TRADCHINESE} "請先從系統匣退出 Looppix Meter，再進行安裝或更新。"
LangString DETAIL_ARM64 ${LANG_TRADCHINESE} "已識別 ARM64，正在安裝對應程式…"
LangString DETAIL_X64 ${LANG_TRADCHINESE} "已識別 Intel/AMD x64，正在安裝對應程式…"
LangString MSG_QUIT_BEFORE_UNINSTALL ${LANG_TRADCHINESE} "請先從系統匣退出 Looppix Meter，再解除安裝。"
LangString MSG_UNINSTALL_CONFIRM ${LANG_TRADCHINESE} "解除安裝前請先從系統匣退出 Looppix Meter。設定與統計快取將會保留。"
LangString SHORTCUT_UNINSTALL ${LANG_TRADCHINESE} "解除安裝"

; --- English (en) ---
!if "${ARCH}" == "universal"
LangString SETUP_CAPTION ${LANG_ENGLISH} "${PRODUCT} ${VERSION} Windows Universal Beta Setup"
LangString WELCOME_TITLE ${LANG_ENGLISH} "Install ${PRODUCT} ${VERSION} (Beta)"
LangString WELCOME_TEXT ${LANG_ENGLISH} "Setup automatically detects Intel/AMD (x64) or ARM64 Windows and installs the matching build. No architecture choice or extra downloads needed.$\r$\n$\r$\nPlease quit Looppix Meter before installing."
!else
LangString SETUP_CAPTION ${LANG_ENGLISH} "${PRODUCT} ${VERSION} (${ARCH}) Beta Setup"
LangString WELCOME_TITLE ${LANG_ENGLISH} "Install ${PRODUCT} ${VERSION} (${ARCH} Beta)"
LangString WELCOME_TEXT ${LANG_ENGLISH} "This will install ${PRODUCT} ${VERSION} (${ARCH} Beta).$\r$\n$\r$\nPlease quit Looppix Meter before installing."
!endif
LangString UNINSTALL_CAPTION ${LANG_ENGLISH} "Uninstall ${PRODUCT}"
LangString DIR_TITLE ${LANG_ENGLISH} "Choose Install Location"
LangString DIR_SUBTITLE ${LANG_ENGLISH} "Choose the folder where ${PRODUCT} will be installed."
LangString DIR_TEXT_TOP ${LANG_ENGLISH} "Setup will install ${PRODUCT} in the following folder. To install in a different folder, click Browse and select another folder."
LangString DIR_DEST ${LANG_ENGLISH} "Destination Folder"
LangString INST_TITLE ${LANG_ENGLISH} "Installing"
LangString INST_SUBTITLE ${LANG_ENGLISH} "Installing ${PRODUCT}, please wait."
LangString INST_FINISH_TITLE ${LANG_ENGLISH} "Installation Complete"
LangString INST_FINISH_SUBTITLE ${LANG_ENGLISH} "Setup completed successfully."
LangString INST_ABORT_TITLE ${LANG_ENGLISH} "Installation Aborted"
LangString INST_ABORT_SUBTITLE ${LANG_ENGLISH} "Setup did not finish."
LangString FINISH_TITLE ${LANG_ENGLISH} "${PRODUCT} Installed"
LangString FINISH_TEXT ${LANG_ENGLISH} "${PRODUCT} has been installed on this PC.$\r$\nClick Finish to close Setup."
LangString FINISH_RUN_TEXT ${LANG_ENGLISH} "Launch Looppix Meter (appears in the system tray)"
LangString ABORT_TEXT ${LANG_ENGLISH} "Are you sure you want to quit ${PRODUCT} Setup?"
LangString UNCONFIRM_TITLE ${LANG_ENGLISH} "Uninstall ${PRODUCT}"
LangString UNCONFIRM_SUBTITLE ${LANG_ENGLISH} "Remove ${PRODUCT} from this PC."
LangString UNCONFIRM_TEXT ${LANG_ENGLISH} "${PRODUCT} will be uninstalled from the folder below. Your settings and usage cache will be kept."
LangString UNINST_TITLE ${LANG_ENGLISH} "Uninstalling"
LangString UNINST_SUBTITLE ${LANG_ENGLISH} "Uninstalling ${PRODUCT}, please wait."
LangString UNINST_FINISH_TITLE ${LANG_ENGLISH} "Uninstall Complete"
LangString UNINST_FINISH_SUBTITLE ${LANG_ENGLISH} "${PRODUCT} has been removed from this PC."
LangString UNINST_ABORT_TITLE ${LANG_ENGLISH} "Uninstall Aborted"
LangString UNINST_ABORT_SUBTITLE ${LANG_ENGLISH} "Uninstall did not finish."
LangString MSG_NEED_WIN10 ${LANG_ENGLISH} "Windows 10 or Windows 11 (recommended) is required."
LangString MSG_UNSUPPORTED_32BIT ${LANG_ENGLISH} "Looppix Meter supports 64-bit x64 (Intel/AMD) and ARM64 Windows. 32-bit Windows is not supported."
LangString MSG_WRONG_ARCH ${LANG_ENGLISH} "This installer does not match this PC's processor. Please use the universal Windows installer."
LangString MSG_QUIT_BEFORE_INSTALL ${LANG_ENGLISH} "Please quit Looppix Meter from the system tray before installing or updating."
LangString DETAIL_ARM64 ${LANG_ENGLISH} "ARM64 detected. Installing ARM64 build…"
LangString DETAIL_X64 ${LANG_ENGLISH} "Intel/AMD x64 detected. Installing x64 build…"
LangString MSG_QUIT_BEFORE_UNINSTALL ${LANG_ENGLISH} "Please quit Looppix Meter from the system tray before uninstalling."
LangString MSG_UNINSTALL_CONFIRM ${LANG_ENGLISH} "Quit Looppix Meter from the system tray before uninstalling. Your settings and usage cache will be kept."
LangString SHORTCUT_UNINSTALL ${LANG_ENGLISH} "Uninstall"

; Automatic Windows display language selection (no language picker dialog).
; zh-TW (1028), zh-HK (3076), zh-MO (5124), zh-Hant (31748) -> TradChinese;
; other Chinese (primary LANGID 0x04) -> SimpChinese; everything else -> English.
!macro SelectLanguage
  System::Call 'kernel32::GetUserDefaultUILanguage() i.r0'
  ${If} $0 == 1028
  ${OrIf} $0 == 3076
  ${OrIf} $0 == 5124
  ${OrIf} $0 == 31748
    StrCpy $LANGUAGE ${LANG_TRADCHINESE}
  ${Else}
    IntOp $1 $0 & 0x03FF
    ${If} $1 == 4
      StrCpy $LANGUAGE ${LANG_SIMPCHINESE}
    ${Else}
      StrCpy $LANGUAGE ${LANG_ENGLISH}
    ${EndIf}
  ${EndIf}
!macroend

Function .onInit
  !insertmacro SelectLanguage
  ${IfNot} ${AtLeastWin10}
    MessageBox MB_ICONSTOP "$(MSG_NEED_WIN10)" /SD IDOK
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
    MessageBox MB_ICONSTOP "$(MSG_UNSUPPORTED_32BIT)" /SD IDOK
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
    MessageBox MB_ICONSTOP "$(MSG_WRONG_ARCH)" /SD IDOK
    SetErrorLevel 2
    Abort
  ${EndIf}
!endif
FunctionEnd
!macro UpdateCheckpoint
  ${If} $R5 != ""
    IfErrors stageFailed
    ; Reopen on each check. If the parent died, its event is gone too.
    System::Call 'kernel32::OpenEventW(i 0x100000, i 0, w "$R5-abort") p.r2'
    StrCmp $2 0 stageFailed
    System::Call 'kernel32::WaitForSingleObject(p r2, i 0) i.r3'
    System::Call 'kernel32::CloseHandle(p r2)'
    StrCmp $3 258 +2
    Goto stageFailed
  ${EndIf}
!macroend
Section "Looppix Meter"
  StrCpy $R5 ""
  ; An in-app update only extracts to NSIS's private temporary directory.
  ; The staged process prepares and validates files before requesting exit.
  ${If} ${Silent}
    ReadEnvStr $0 "METER_UPDATE_SESSION"
    ${If} $0 != ""
      StrCpy $R5 $0 32
      ClearErrors
      InitPluginsDir
      IfErrors stageFailed
      StrCpy $INSTDIR "$PLUGINSDIR\app"
      SetOutPath "$INSTDIR"
      IfErrors stageFailed
      Goto extract
    ${EndIf}
  ${EndIf}
  ; A running copy locks its files. Do not kill unrelated user processes.
  ReadEnvStr $1 "USERNAME"
  System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w "Local\LooppixMeter-$1") p.r0'
  ${If} $0 P<> 0
    System::Call 'kernel32::CloseHandle(p r0)'
    MessageBox MB_ICONEXCLAMATION "$(MSG_QUIT_BEFORE_INSTALL)" /SD IDOK
    Abort
  ${EndIf}
  SetOutPath "$INSTDIR"
extract:
!if "${ARCH}" == "universal"
  ${If} $MeterArch == "arm64"
    DetailPrint "$(DETAIL_ARM64)"
    File /r "${PAYLOAD_ARM64}\*.*"
  ${ElseIf} $MeterArch == "x64"
    DetailPrint "$(DETAIL_X64)"
    File /r "${PAYLOAD_X64}\*.*"
  ${Else}
    SetErrorLevel 2
    Abort
  ${EndIf}
!else
!ifdef EXTRACT
  !include "${EXTRACT}"
!else
  File /r "${PAYLOAD}\*.*"
!endif
!endif
  File /oname=使用说明.md "..\README.md"
  File /oname=隐私说明.md "..\Docs\隐私说明.md"
  File /oname=README.zh-Hant.md "..\README.zh-Hant.md"
  File /oname=README.en.md "..\README.en.md"
  File /oname=Privacy.zh-Hant.md "..\Docs\Privacy.zh-Hant.md"
  File /oname=Privacy.en.md "..\Docs\Privacy.en.md"
  File /oname=LICENSE "..\..\LICENSE"
  File /oname=TRADEMARKS.md "..\..\TRADEMARKS.md"
  ${If} ${Silent}
    ReadEnvStr $0 "METER_UPDATE_SESSION"
    ${If} $0 != ""
      IfErrors stageFailed
      WriteUninstaller "$PLUGINSDIR\app\Uninstall.exe"
      IfErrors stageFailed
      ExecWait '"$PLUGINSDIR\app\LooppixMeter.exe" --apply-update' $0
      IfErrors stageFailed
      SetOutPath "$TEMP"
      SetErrorLevel $0
      Quit
stageFailed:
      SetOutPath "$TEMP"
      SetErrorLevel 10
      Quit
    ${EndIf}
  ${EndIf}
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
  ; Remove any prior language's uninstall shortcut so upgrading never leaves duplicates.
  Delete "$SMPROGRAMS\Looppix Meter\卸载.lnk"
  Delete "$SMPROGRAMS\Looppix Meter\解除安裝.lnk"
  Delete "$SMPROGRAMS\Looppix Meter\Uninstall.lnk"
  CreateShortcut "$SMPROGRAMS\Looppix Meter\$(SHORTCUT_UNINSTALL).lnk" "$INSTDIR\Uninstall.exe"
SectionEnd
Function un.onInit
  !insertmacro SelectLanguage
  ReadEnvStr $1 "USERNAME"
  System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w "Local\LooppixMeter-$1") p.r0'
  ${If} $0 P<> 0
    System::Call 'kernel32::CloseHandle(p r0)'
    MessageBox MB_ICONEXCLAMATION "$(MSG_QUIT_BEFORE_UNINSTALL)" /SD IDOK
    Abort
  ${EndIf}
FunctionEnd
Section "Uninstall"
  MessageBox MB_OKCANCEL "$(MSG_UNINSTALL_CONFIRM)" /SD IDCANCEL IDOK +2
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
  Delete "$SMPROGRAMS\Looppix Meter\解除安裝.lnk"
  Delete "$SMPROGRAMS\Looppix Meter\Uninstall.lnk"
  RMDir "$SMPROGRAMS\Looppix Meter"
keepShortcuts:
  ; Remove only files shipped by this product, never user documents or settings.
  !include "uninstall-files-${ARCH}.nsh"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
