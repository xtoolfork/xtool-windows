; Inno Setup 6 script for xtool-windows (native iOS development on Windows)
; Build with:
;   ISCC.exe /DAppVersion=2.0.0-win.2 /DPayloadDir=<path-to-xtool-windows-x64> Windows\installer.iss

#ifndef AppVersion
  #define AppVersion "2.0.0-win.2"
#endif

#ifndef PayloadDir
  #define PayloadDir "out\dist\xtool-windows-x64"
#endif

#define AppName "xtool for Windows"
#define AppPublisher "xtoolfork"
#define AppURL "https://github.com/xtoolfork/xtool-windows"

[Setup]
AppId={{8E9D5C4F-6B3A-4E2F-9A1D-7C8B5E4F3A21}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} v{#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}/issues
AppUpdatesURL={#AppURL}/releases
DefaultDirName={localappdata}\xtool
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE.md
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
ChangesEnvironment=yes
Compression=lzma2/normal
SolidCompression=yes
WizardStyle=modern
OutputDir=out\dist
OutputBaseFilename=xtool-windows-v{#AppVersion}-x64-setup
UninstallDisplayName={#AppName}
UninstallDisplayIcon={app}\bin\xtool.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[CustomMessages]
english.AddToPath=Add xtool to user PATH (recommended)
russian.AddToPath=Добавить xtool в пользовательский PATH (рекомендуется)
english.CreateAlias=Create xtoolw command alias
russian.CreateAlias=Создать алиас команды xtoolw
english.RunDoctor=Run xtool doctor to check environment
russian.RunDoctor=Запустить xtool doctor для проверки окружения

[Tasks]
Name: "addpath"; Description: "{cm:AddToPath}"; Flags: checkedonce
Name: "xtoolwalias"; Description: "{cm:CreateAlias}"; Flags: checkedonce

[Files]
Source: "{#PayloadDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[UninstallDelete]
Type: files; Name: "{app}\bin\xtoolw.cmd"

[Run]
Filename: "{cmd}"; Parameters: "/k """"{app}\bin\xtool.exe"" doctor"""; Description: "{cm:RunDoctor}"; Flags: postinstall nowait skipifsilent

[Code]
const
  EnvKey = 'Environment';

function NormalizePathEntry(const S: string): string;
var
  R: string;
begin
  R := Trim(S);
  while (Length(R) > 1) and (R[Length(R)] = '\') do
    Delete(R, Length(R), 1);
  Result := LowerCase(R);
end;

procedure AddDirToUserPath(const Dir: string);
var
  OldPath, NewPath, NormDir, Entry: string;
  P: Integer;
  Remaining: string;
  Found: Boolean;
begin
  if not RegQueryStringValue(HKEY_CURRENT_USER, EnvKey, 'Path', OldPath) then
    OldPath := '';

  NormDir := NormalizePathEntry(Dir);
  Remaining := OldPath;
  Found := False;
  while Remaining <> '' do
  begin
    P := Pos(';', Remaining);
    if P > 0 then
    begin
      Entry := Copy(Remaining, 1, P - 1);
      Delete(Remaining, 1, P);
    end
    else
    begin
      Entry := Remaining;
      Remaining := '';
    end;
    if NormalizePathEntry(Entry) = NormDir then
    begin
      Found := True;
      Break;
    end;
  end;

  if not Found then
  begin
    if (OldPath <> '') and (OldPath[Length(OldPath)] <> ';') then
      NewPath := OldPath + ';' + Dir
    else
      NewPath := OldPath + Dir;
    RegWriteExpandStringValue(HKEY_CURRENT_USER, EnvKey, 'Path', NewPath);
  end;
end;

procedure RemoveDirFromUserPath(const Dir: string);
var
  OldPath, NewPath, NormDir, Entry, Remaining: string;
  P: Integer;
begin
  if not RegQueryStringValue(HKEY_CURRENT_USER, EnvKey, 'Path', OldPath) then
    Exit;

  NormDir := NormalizePathEntry(Dir);
  Remaining := OldPath;
  NewPath := '';
  while Remaining <> '' do
  begin
    P := Pos(';', Remaining);
    if P > 0 then
    begin
      Entry := Copy(Remaining, 1, P - 1);
      Delete(Remaining, 1, P);
    end
    else
    begin
      Entry := Remaining;
      Remaining := '';
    end;
    if (Trim(Entry) <> '') and (NormalizePathEntry(Entry) <> NormDir) then
    begin
      if NewPath <> '' then
        NewPath := NewPath + ';';
      NewPath := NewPath + Entry;
    end;
  end;

  if NewPath <> OldPath then
    RegWriteExpandStringValue(HKEY_CURRENT_USER, EnvKey, 'Path', NewPath);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  BinDir: string;
begin
  if CurStep = ssPostInstall then
  begin
    BinDir := ExpandConstant('{app}\bin');
    if WizardIsTaskSelected('addpath') then
      AddDirToUserPath(BinDir);
    if WizardIsTaskSelected('xtoolwalias') then
      SaveStringToFile(BinDir + '\xtoolw.cmd', '@echo off'#13#10'"%~dp0xtool.exe" %*'#13#10, False);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    RemoveDirFromUserPath(ExpandConstant('{app}\bin'));
end;
