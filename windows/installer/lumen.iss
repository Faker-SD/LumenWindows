; Lumen for Windows' installer, built by the windows workflow with Inno Setup 6.
; Installs for the current user, so it needs no administrator. It writes only the
; program folder and shortcuts: sources, settings and passwords live in
; %APPDATA%\com.lumentv\Lumen, which it never touches, so an update keeps all of it.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppGuid "6E2B1C54-8F0A-4D7B-9C3E-5A41B7D9F2C8"
; the compiler is 32-bit, so System32 would show it the 32-bit runtime: Sysnative is the real one
#define SysDir GetEnv("SystemRoot") + "\Sysnative"

[Setup]
AppId={{{#AppGuid}}
AppName=Lumen
AppVersion={#AppVersion}
AppVerName=Lumen {#AppVersion}
AppPublisher=Lumen
DefaultDirName={autopf}\Lumen
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\build\installer
OutputBaseFilename=Lumen-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\lumen.exe
UninstallDisplayName=Lumen
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
; A Lumen left open would keep its old files, so it is closed without asking.
CloseApplications=force
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; The Visual C++ runtime, beside the app, for a PC that has never had it.
Source: "{#SysDir}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SysDir}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SysDir}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Lumen"; Filename: "{app}\lumen.exe"
Name: "{autodesktop}\Lumen"; Filename: "{app}\lumen.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\lumen.exe"; Description: "{cm:LaunchProgram,Lumen}"; Flags: nowait postinstall skipifsilent
; An update from inside Lumen runs this silently, so Lumen opens again by itself.
Filename: "{app}\lumen.exe"; Flags: nowait skipifnotsilent

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN ""Lumen recordings"" /F"; Flags: runhidden; RunOnceId: "RemoveRecordingTask"

[Code]
procedure CurStepChanged(CurStep: TSetupStep);
var
  Code: Integer;
begin
  // any Lumen still open is closed first, so none of its files are left in use
  if CurStep = ssInstall then Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM lumen.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;
