; Heatpaper installer for Windows (built by tools/release.py with Inno Setup 6).
; Per-user install: no admin prompt. Silent mode (/VERYSILENT) is used by in-app updates.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\build\release"
#endif

[Setup]
; Never change AppId: Windows uses it to recognise updates of the same app.
AppId={{6E7C2B4A-1F0D-4C59-9E2B-8A4F3D1C7B62}
AppName=Heatpaper
AppVersion={#AppVersion}
AppVerName=Heatpaper {#AppVersion}
AppPublisher=Heatpaper
AppPublisherURL=https://github.com/mallesh-bot/Heatpaper
AppSupportURL=https://github.com/mallesh-bot/Heatpaper/issues
DefaultDirName={localappdata}\Programs\Heatpaper
DefaultGroupName=Heatpaper
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir={#OutputDir}
OutputBaseFilename=Heatpaper-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\Heatpaper.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Close a running Heatpaper (it lives in the tray) before replacing its files.
CloseApplications=force
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Heatpaper"; Filename: "{app}\Heatpaper.exe"
Name: "{autodesktop}\Heatpaper"; Filename: "{app}\Heatpaper.exe"; Tasks: desktopicon

[Run]
; Normal install: offer to open it. Silent update: reopen it automatically.
Filename: "{app}\Heatpaper.exe"; Description: "Open Heatpaper"; Flags: nowait postinstall skipifsilent
Filename: "{app}\Heatpaper.exe"; Flags: nowait; Check: WizardSilent

[UninstallRun]
Filename: "{cmd}"; Parameters: "/C taskkill /IM Heatpaper.exe /F"; Flags: runhidden; RunOnceId: "StopHeatpaper"

[UninstallDelete]
Type: filesandordirs; Name: "{localappdata}\Heatpaper"

[Registry]
; Remove the "start with Windows" entry on uninstall.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Heatpaper"; Flags: uninsdeletevalue dontcreatekey
