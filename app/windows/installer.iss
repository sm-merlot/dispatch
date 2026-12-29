; Makes Dispatch-Setup.exe with Inno Setup: iscc /DVersion=1.2.3 installer.iss
; For the user alone, so that it needs no administrator. A newer one takes the
; place of the older; the chats are in %APPDATA%\scme0\Dispatch and stay.
#ifndef Version
  #define Version "0.0.0"
#endif

[Setup]
; Never change it: it is how Windows knows a newer version of the same app.
AppId={{6E0B5F0C-6C0C-4B6E-9C55-3B1B7E0D5A41}
AppName=Dispatch
AppVersion={#Version}
AppPublisher=scme0
AppMutex=DispatchApp
DefaultDirName={autopf}\Dispatch
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\Dispatch.exe
OutputDir=..\build\windows
OutputBaseFilename=Dispatch-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[InstallDelete]
; What an older version had and this one doesn't.
Type: filesandordirs; Name: "{app}\data"
Type: files; Name: "{app}\*.dll"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
Source: "..\macos\Runner\Assets.xcassets\AppIcon.appiconset\app_icon_128.png"; DestDir: "{app}"; DestName: "icon.png"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Dispatch"; Filename: "{app}\Dispatch.exe"
Name: "{autodesktop}\Dispatch"; Filename: "{app}\Dispatch.exe"; Tasks: desktopicon

[Registry]
; Whose the notifications are (runner/toasts.cpp).
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\scme0.Dispatch"; ValueType: string; ValueName: "DisplayName"; ValueData: "Dispatch"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\scme0.Dispatch"; ValueType: string; ValueName: "IconUri"; ValueData: "{app}\icon.png"
; Links to invitations, which say themselves which server they are for, and
; notifications that are clicked.
Root: HKCU; Subkey: "Software\Classes\com.scme0.dispatch"; ValueType: string; ValueData: "URL:Dispatch"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\com.scme0.dispatch"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\com.scme0.dispatch\shell\open\command"; ValueType: string; ValueData: """{app}\Dispatch.exe"" ""%1"""
; Starting with Windows, when that was switched on in the app.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Dispatch"; Flags: uninsdeletevalue

[Run]
Filename: "{app}\Dispatch.exe"; Description: "{cm:LaunchProgram,Dispatch}"; Flags: nowait postinstall skipifsilent
; After the app updated itself (lib/update/windows.dart).
Filename: "{app}\Dispatch.exe"; Parameters: "--{param:again}"; Flags: nowait; Check: StartsAgain

[Code]
function StartsAgain: Boolean;
var
  Again: String;
begin
  Again := ExpandConstant('{param:again|no}');
  Result := (Again = 'hidden') or (Again = 'minimized') or (Again = 'normal');
end;

{ The app that runs an update ends right after: waits for that, up to half a
  minute. Whoever starts it by hand is asked to close the app instead. }
function InitializeSetup: Boolean;
var
  I: Integer;
begin
  if ExpandConstant('{param:update|0}') = '1' then
    for I := 1 to 150 do begin
      if not CheckForMutexes('DispatchApp') then break;
      Sleep(200);
    end;
  Result := True;
end;
