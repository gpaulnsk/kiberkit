; Kiberkit installer (Inno Setup 6).
; Per-user install: no admin rights, writable for the built-in updater.
#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\out\client"
#endif

#define AppName "Kiberkit"
#define AppPublisher "Kiberkit"
#define AppExeName "Kiberkit.Windows.Wpf.exe"

[Setup]
AppId={{6F1C2A54-9B3E-4C7D-8E21-5A0D4B7C9E31}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={localappdata}\Programs\Kiberkit
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
UsePreviousAppDir=no
PrivilegesRequired=lowest
OutputDir=..\out
OutputBaseFilename=kiberkit-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayName={#AppName}
UninstallDisplayIcon={app}\{#AppExeName}
CloseApplications=yes
RestartApplications=no
MinVersion=10.0
VersionInfoCompany={#AppPublisher}
VersionInfoProductName={#AppName}
VersionInfoDescription=Kiberkit setup

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[InstallDelete]
Type: filesandordirs; Name: "{app}\core"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Registry]
Root: HKCU; Subkey: "Software\Classes\kiberkit"; ValueType: string; ValueName: ""; ValueData: "URL:Kiberkit enrollment"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\kiberkit"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\kiberkit\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\{#AppExeName}"",0"
Root: HKCU; Subkey: "Software\Classes\kiberkit\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#AppExeName}"" ""%1"""

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}\backups"
Type: files; Name: "{app}\update.log"

[Code]
function GetInviteConfig(var ServerUrl, CertPin: String): Boolean;
var
  FileName, Rest, Host, Port, Pin: String;
  P1, P2, I, PrefixLen: Integer;
begin
  Result := False;
  ServerUrl := '';
  CertPin := '';
  FileName := ExtractFileName(ExpandConstant('{srcexe}'));
  if Pos('kiberkit-setup-', LowerCase(FileName)) <> 1 then Exit;
  PrefixLen := Length('kiberkit-setup-');
  Rest := Copy(FileName, PrefixLen + 1, Length(FileName) - PrefixLen);
  if LowerCase(Copy(Rest, Length(Rest) - 3, 4)) = '.exe' then
    Rest := Copy(Rest, 1, Length(Rest) - 4);
  P1 := 0;
  P2 := 0;
  for I := Length(Rest) downto 1 do
  begin
    if Rest[I] = '_' then
    begin
      if P2 = 0 then
        P2 := I
      else
      begin
        P1 := I;
        Break;
      end;
    end;
  end;
  if (P1 <= 1) or (P2 <= P1 + 1) then Exit;
  Host := Copy(Rest, 1, P1 - 1);
  Port := Copy(Rest, P1 + 1, P2 - P1 - 1);
  Pin := Copy(Rest, P2 + 1, Length(Rest) - P2);
  if Host = '' then Exit;
  if Port = '' then Port := '443';
  if Port = '443' then
    ServerUrl := 'https://' + Host
  else
    ServerUrl := 'https://' + Host + ':' + Port;
  CertPin := Pin;
  Result := True;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ServerUrl, CertPin, Dir, Path, Json: String;
  SL: TStringList;
begin
  if CurStep <> ssInstall then Exit;
  if not GetInviteConfig(ServerUrl, CertPin) then Exit;
  Dir := ExpandConstant('{userappdata}\Kiberkit\Client\data');
  ForceDirectories(Dir);
  Path := Dir + '\server.json';
  Json := '{"server_url":"' + ServerUrl + '","cert_pin":"' + CertPin + '","name":""}';
  SL := TStringList.Create;
  try
    SL.Text := Json;
    SL.SaveToFile(Path);
  finally
    SL.Free;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  if FileExists(ExpandConstant('{app}\Kiberkit.Windows.Wpf.exe')) then
  begin
    Exec(ExpandConstant('{app}\Kiberkit.Windows.Wpf.exe'), '--exit', '', SW_HIDE,
      ewNoWait, ResultCode);
    Sleep(1500);
  end;
  Result := '';
end;
