; SnapKam's Windows installer (NSIS 3, Modern UI 2).
;
;   makensis -DVERSION=0.1.0 -DDIST=path\to\dist\ANDY-Cam -DOUTFILE=ANDY-Cam-Setup.exe windows/installer/snapkam.nsi
;
; windows/build-msys2.sh runs it once dist\ANDY-Cam is staged. The installer
; puts SnapKam in Program Files, registers the SnapKam camera (64-bit for
; 64-bit apps, 32-bit for 32-bit ones) and adds it to Add or remove programs.
; The uninstaller takes the camera out again.

Unicode true
ManifestDPIAware true

!ifndef DIST
  !error "Give -DDIST= the staged dist\ANDY-Cam folder."
!endif
!ifndef VERSION
  !define VERSION 0.1.0
!endif
!ifndef OUTFILE
  !define OUTFILE "ANDY-Cam-Setup.exe"
!endif

!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\ANDY Cam"
; The program's earlier name: an install under it is taken away (camera, files, shortcuts).
!define OLD_UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\SnapKam"
!define EXE "ANDY Cam.exe"
!define CAMERA64 "andycam-camera64.dll"
!define CAMERA32 "andycam-camera32.dll"

!include "MUI2.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"

Name "ANDY Cam"
OutFile "${OUTFILE}"
InstallDir "$PROGRAMFILES64\ANDY Cam"
InstallDirRegKey HKLM "${UNINSTALL_KEY}" "InstallLocation"
RequestExecutionLevel admin
SetCompressor /SOLID lzma
SetCompressorDictSize 64
BrandingText "ANDY Cam ${VERSION}"

VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "ANDY Cam"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "FileDescription" "ANDY Cam installer"
VIAddVersionKey "LegalCopyright" "MIT License"

!define MUI_ICON "..\..\native\packaging\snapkam.ico"
!define MUI_UNICON "..\..\native\packaging\snapkam.ico"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "This installs ANDY Cam, Lenses and live effects for your camera, and the ANDY Cam camera that video call apps can use.$\r$\n$\r$\nANDY Cam's own effects work straight away. Lenses need Snap Camera's resource files, which ANDY Cam offers to download the first time you open it.$\r$\n$\r$\nVideo call apps that are open keep the ANDY Cam camera they have until you restart them."
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_TEXT "Open ANDY Cam"
!define MUI_FINISHPAGE_RUN_FUNCTION OpenSnapKamAsUser
!define MUI_FINISHPAGE_SHOWREADME "$INSTDIR\THIRD-PARTY.txt"
!define MUI_FINISHPAGE_SHOWREADME_TEXT "Show the third-party notices"
!define MUI_FINISHPAGE_SHOWREADME_NOTCHECKED

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "${DIST}\LICENSE.txt"
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Function .onInit
  ${IfNot} ${AtLeastWin10}
    MessageBox MB_ICONSTOP|MB_OK "ANDY Cam needs Windows 10 or later." /SD IDOK
    Abort
  ${EndIf}
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP|MB_OK "ANDY Cam needs 64-bit Windows." /SD IDOK
    Abort
  ${EndIf}
  SetRegView 64
  SetShellVarContext all
FunctionEnd

Function un.onInit
  SetRegView 64
  SetShellVarContext all
FunctionEnd

; "Open SnapKam" on the last page. The installer runs as administrator, and a
; program it started would too: what SnapKam downloads and imports would then
; belong to the Administrators group. Explorer, which runs as the signed-in
; user, starts it instead, as the Start menu would.
Function OpenSnapKamAsUser
  Exec '"$WINDIR\explorer.exe" "$INSTDIR\${EXE}"'
FunctionEnd

; Waits until the installed SnapKam is closed, since a running program's files
; can be neither replaced nor removed. Windows refuses to open a file in use
; for writing, which is how this tells.
!macro WaitForSnapKamClosedFunction UN
Function ${UN}WaitForSnapKamClosed
  ${DoWhile} ${FileExists} "$INSTDIR\${EXE}"
    ClearErrors
    FileOpen $0 "$INSTDIR\${EXE}" a
    ${IfNot} ${Errors}
      FileClose $0
      ${Break}
    ${EndIf}
    MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "ANDY Cam is open. Close it, then click Retry.$\r$\n$\r$\nCancel stops here, before anything is changed." /SD IDCANCEL IDRETRY retry
    Abort "ANDY Cam is open."
  retry:
  ${Loop}
FunctionEnd
!macroend
!insertmacro WaitForSnapKamClosedFunction ""
!insertmacro WaitForSnapKamClosedFunction "un."

; Video call apps and browsers keep the camera's DLL loaded, and Windows does
; not let a file in use be replaced, only renamed. The old one is moved aside
; and goes once nothing holds it (at the latest when Windows restarts); those
; apps get the new camera when they next start.
!macro MoveAside FILE
  ${If} ${FileExists} "$INSTDIR\${FILE}"
    GetTempFileName $1 "$INSTDIR"
    Delete $1
    Rename "$INSTDIR\${FILE}" $1
    Delete /REBOOTOK $1
  ${EndIf}
!macroend

; Registers (or with /u, unregisters) both camera DLLs in $INSTDIR. The
; 64-bit regsvr32 is reached with file system redirection off; the 32-bit
; one lives in SysWOW64.
!macro CameraRegistration UN FLAGS RESULT
  ${DisableX64FSRedirection}
  ExecWait '"$WINDIR\System32\regsvr32.exe" /s ${FLAGS} "$INSTDIR\${CAMERA64}"' ${RESULT}
  ${EnableX64FSRedirection}
  ExecWait '"$WINDIR\SysWOW64\regsvr32.exe" /s ${FLAGS} "$INSTDIR\${CAMERA32}"'
!macroend

; The install from before the program was ANDY Cam (Program Files\SnapKam): its camera is
; unregistered, its folder, shortcuts and entry in Add or remove programs removed.
Function RemoveOldInstall
  ReadRegStr $2 HKLM "${OLD_UNINSTALL_KEY}" "InstallLocation"
  ${If} $2 == ""
    StrCpy $2 "$PROGRAMFILES64\SnapKam"
  ${EndIf}
  ${If} ${FileExists} "$2\snapkam.exe"
    ${DoWhile} ${FileExists} "$2\snapkam.exe"
      ClearErrors
      FileOpen $0 "$2\snapkam.exe" a
      ${IfNot} ${Errors}
        FileClose $0
        ${Break}
      ${EndIf}
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "The old version (SnapKam) is open. Close it (icon by the clock → Quit), then click Retry." /SD IDCANCEL IDRETRY oldretry
      Abort "The old version is open."
    oldretry:
    ${Loop}
    ${DisableX64FSRedirection}
    ExecWait '"$WINDIR\System32\regsvr32.exe" /s /u "$2\snapkam-camera64.dll"'
    ${EnableX64FSRedirection}
    ExecWait '"$WINDIR\SysWOW64\regsvr32.exe" /s /u "$2\snapkam-camera32.dll"'
    ${GetFileName} "$2" $3
    ${If} $3 == "SnapKam"
      RMDir /r /REBOOTOK "$2"
    ${EndIf}
  ${EndIf}
  DeleteRegKey HKLM "${OLD_UNINSTALL_KEY}"
  Delete "$SMPROGRAMS\SnapKam.lnk"
  Delete "$DESKTOP\SnapKam.lnk"
FunctionEnd

Section "ANDY Cam (required)" SectionProgram
  SectionIn RO
  SetOutPath "$INSTDIR"
  Call WaitForSnapKamClosed
  Call RemoveOldInstall
  SetOutPath "$INSTDIR"
  ; An earlier version's camera is taken out before its files are replaced.
  ${If} ${FileExists} "$INSTDIR\${CAMERA64}"
    !insertmacro CameraRegistration "" "/u" $0
  ${EndIf}
  !insertmacro MoveAside "${CAMERA64}"
  !insertmacro MoveAside "${CAMERA32}"
  ; A camera still in use is deleted at the next restart, but that is no reason
  ; to ask for one: the finish page keeps "Open SnapKam" instead.
  SetRebootFlag false
  File /r "${DIST}\*.*"

  !insertmacro CameraRegistration "" "" $0
  ${If} $0 != 0
    DetailPrint "The ANDY Cam camera could not be registered (regsvr32 returned $0)."
    MessageBox MB_ICONEXCLAMATION|MB_OK "The ANDY Cam camera could not be registered (error $0). ANDY Cam will still run, but other apps will not see its camera. Try installing again." /SD IDOK
  ${EndIf}

  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\ANDY Cam.lnk" "$INSTDIR\${EXE}"

  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayName" "ANDY Cam"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "Publisher" "ANDY Cam"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\${EXE}"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKLM "${UNINSTALL_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKLM "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINSTALL_KEY}" "NoRepair" 1
  ${GetSize} "$INSTDIR" "/S=0K" $1 $2 $3
  WriteRegDWORD HKLM "${UNINSTALL_KEY}" "EstimatedSize" $1
SectionEnd

Section /o "Desktop shortcut" SectionDesktop
  CreateShortcut "$DESKTOP\ANDY Cam.lnk" "$INSTDIR\${EXE}"
SectionEnd

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SectionProgram} "ANDY Cam and the ANDY Cam camera."
  !insertmacro MUI_DESCRIPTION_TEXT ${SectionDesktop} "An ANDY Cam shortcut on the desktop."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

Section "Uninstall"
  Call un.WaitForSnapKamClosed
  !insertmacro CameraRegistration "un." "/u" $0
  Delete "$SMPROGRAMS\ANDY Cam.lnk"
  Delete "$DESKTOP\ANDY Cam.lnk"
  DeleteRegKey HKLM "${UNINSTALL_KEY}"

  ; The whole folder goes only if it is SnapKam's own; otherwise only what
  ; the installer put there, in case it was installed into a shared folder.
  ${GetFileName} "$INSTDIR" $1
  ${If} $1 == "ANDY Cam"
  ${AndIf} ${FileExists} "$INSTDIR\${EXE}"
    RMDir /r "$INSTDIR"
  ${Else}
    Delete "$INSTDIR\${EXE}"
    Delete "$INSTDIR\${CAMERA64}"
    Delete "$INSTDIR\${CAMERA32}"
    Delete "$INSTDIR\Uninstall.exe"
    RMDir "$INSTDIR"
  ${EndIf}

  ; What SnapKam downloaded and made for this user. Their own effects and
  ; settings stay.
  SetShellVarContext current
  MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Also remove the Lens files ANDY Cam downloaded and your Lens catalog?" /SD IDNO IDNO keep
    RMDir /r "$LOCALAPPDATA\ANDY Cam\runtime"
    RMDir "$LOCALAPPDATA\ANDY Cam"
  keep:
SectionEnd
