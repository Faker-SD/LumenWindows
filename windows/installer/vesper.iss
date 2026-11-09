; Vesper's Windows installer, built by build-installer.ps1 with Inno Setup 6.
; Installs for the current user, so it needs no administrator.
;
; It writes only the program folder and shortcuts. A person's sources, settings
; profiles and passwords live in %APPDATA%\com.vesperplayer\vesper, which this
; never touches, so an update keeps all of it. Keep it that way: no
; [InstallDelete] or [UninstallDelete] may reach it. The folder's name comes
; from Runner.rc's CompanyName and ProductName, which must never change.

#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
; Vesper's own. A test build passes another, so it never touches a real installation.
#ifndef AppGuid
  #define AppGuid "346CF371-2557-4F23-8307-BF07246CF9AC"
#endif
; The compiler is 32-bit, so System32 would show it the 32-bit runtime. Sysnative is the real one.
#define SysDir GetEnv("SystemRoot") + "\Sysnative"

[Setup]
AppId={{{#AppGuid}}
AppName=Vesper
AppVersion={#AppVersion}
AppVerName=Vesper {#AppVersion}
AppPublisher=Vesper
DefaultDirName={autopf}\Vesper
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
DisableWelcomePage=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\build\installer
OutputBaseFilename=Vesper-Setup-{#AppVersion}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\vesper.exe
UninstallDisplayName=Vesper
WizardStyle=modern
WizardImageFile=wizard-large-100.bmp,wizard-large-125.bmp,wizard-large-150.bmp,wizard-large-175.bmp,wizard-large-200.bmp,wizard-large-225.bmp,wizard-large-250.bmp
WizardSmallImageFile=wizard-small-100.bmp,wizard-small-125.bmp,wizard-small-150.bmp,wizard-small-175.bmp,wizard-small-200.bmp,wizard-small-225.bmp,wizard-small-250.bmp
Compression=lzma2/max
SolidCompression=yes
; A Vesper left open would keep its old files, so it is closed without asking.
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
Name: "{autoprograms}\Vesper"; Filename: "{app}\vesper.exe"
Name: "{autodesktop}\Vesper"; Filename: "{app}\vesper.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\vesper.exe"; Description: "{cm:LaunchProgram,Vesper}"; Flags: nowait postinstall skipifsilent
; An update from inside Vesper runs this silently, so Vesper opens again by itself.
Filename: "{app}\vesper.exe"; Flags: nowait skipifnotsilent

[UninstallRun]
; The task that starts Vesper for a scheduled recording goes with it.
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN ""Vesper recordings"" /F"; Flags: runhidden; RunOnceId: "RemoveRecordingTask"

[Code]
const
  UninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{{#AppGuid}}_is1';

// Only one Vesper should be on a PC. Any copy still open, from this folder or
// another, is closed first, so none of its files are left behind in use.
procedure CloseEveryVesper();
var
  Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM vesper.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

// A copy installed somewhere else, such as for all users, would keep its own
// shortcuts and keep opening the old version. Its own uninstaller removes it.
// That never reaches a person's sources, settings or passwords, which live
// apart in %APPDATA%.
procedure RemoveCopyAt(RootKey: Integer);
var
  Dir, Uninstaller: String;
  Code: Integer;
begin
  if not RegQueryStringValue(RootKey, UninstallKey, 'InstallLocation', Dir) then Exit;
  if CompareText(RemoveBackslashUnlessRoot(Dir), RemoveBackslashUnlessRoot(ExpandConstant('{app}'))) = 0 then Exit;
  if not RegQueryStringValue(RootKey, UninstallKey, 'UninstallString', Uninstaller) then Exit;
  Uninstaller := RemoveQuotes(Uninstaller);
  if not FileExists(Uninstaller) then Exit;
  Log('Removing the other copy of Vesper in ' + Dir);
  // ShellExec, so Windows can ask for permission when that copy was installed for everyone.
  ShellExec('', Uninstaller, '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then CloseEveryVesper();
  if CurStep = ssPostInstall then
  begin
    RemoveCopyAt(HKLM64);
    RemoveCopyAt(HKLM32);
  end;
end;
