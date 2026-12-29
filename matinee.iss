; Copyright (C) 2024-2026 Swissmakers GmbH
; Author: Michael André Reber
; License: AGPL-3.0-or-later
; https://github.com/getmatinee/matinee
;
; Windows installer that sets up the backend and web interface as services from the dist/ payload build.sh assembles

#ifndef MyAppVersion
  #define MyAppVersion "0.0.0"
#endif

[Setup]
AppId={{7E1B4A96-3D0A-4C64-9A34-BD6A19C86E11}
AppName=Matinee
AppVersion={#MyAppVersion}
AppPublisher=Swissmakers GmbH
AppPublisherURL=https://github.com/getmatinee/matinee
AppSupportURL=https://github.com/getmatinee/matinee/issues
DefaultDirName={autopf}\Matinee
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
LicenseFile=dist\LICENSE
OutputDir=out
OutputBaseFilename=Matinee-Setup-{#MyAppVersion}-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\server\matinee-server.exe

[Files]
Source: "dist\server\*"; DestDir: "{app}\server"; Flags: ignoreversion recursesubdirs
Source: "dist\web\*"; DestDir: "{app}\web"; Flags: ignoreversion recursesubdirs
Source: "dist\node\*"; DestDir: "{app}\node"; Flags: ignoreversion
Source: "dist\ffmpeg\*"; DestDir: "{app}\ffmpeg"; Flags: ignoreversion recursesubdirs
Source: "dist\winsw\WinSW.exe"; DestDir: "{app}\svc"; Flags: ignoreversion
Source: "services\matinee-server.xml"; DestDir: "{app}\svc\templates"; Flags: ignoreversion
Source: "services\matinee-web.xml"; DestDir: "{app}\svc\templates"; Flags: ignoreversion
Source: "scripts\postinstall.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "scripts\service-config.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "scripts\preuninstall.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion

[Dirs]
Name: "{commonappdata}\Matinee"

[UninstallRun]
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\preuninstall.ps1"" -AppDir ""{app}"""; \
  RunOnceId: "StopServices"; Flags: runhidden

[UninstallDelete]
Type: files; Name: "{app}\svc\matinee-server.xml"
Type: files; Name: "{app}\svc\matinee-web.xml"
Type: files; Name: "{app}\svc\matinee-server.exe"
Type: files; Name: "{app}\svc\matinee-web.exe"

[Code]
var
  MediaPage: TInputDirWizardPage;
  ServiceSetupError: string;

procedure InitializeWizard;
begin
  MediaPage := CreateInputDirPage(wpSelectDir,
    'Media folder', 'Where are your media files?',
    'Matinee scans this folder for movies, series, music and audiobooks. ' +
    'You can add more libraries later in the admin settings.',
    False, '');
  MediaPage.Add('');
  MediaPage.Values[0] := 'C:\Media';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
  Parameters: string;
begin
  if CurStep = ssPostInstall then
  begin
    WizardForm.StatusLabel.Caption := 'Setting up services...';
    Parameters := '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\scripts\postinstall.ps1') + '"'
      + ' -AppDir "' + ExpandConstant('{app}') + '"'
      + ' -DataDir "' + ExpandConstant('{commonappdata}\Matinee') + '"'
      + ' -MediaDir "' + MediaPage.Values[0] + '"';
    if not Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'), Parameters, '', SW_HIDE, ewWaitUntilTerminated, ResultCode) then
      ServiceSetupError := 'Could not start the Matinee service installer.'
    else if ResultCode <> 0 then
      ServiceSetupError := 'Could not install or start the Matinee services. Exit code ' + IntToStr(ResultCode) + '.';
    if ServiceSetupError <> '' then
      Log(ServiceSetupError);
  end;
end;

function GetCustomSetupExitCode: Integer;
begin
  Result := 0;
  if ServiceSetupError <> '' then
    Result := 1;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if (CurPageID = wpFinished) and (ServiceSetupError <> '') then
  begin
    WizardForm.FinishedHeadingLabel.Caption := 'Matinee service setup failed';
    WizardForm.FinishedLabel.Caption := ServiceSetupError + #13#10 + #13#10
      + 'Check the installation log in ' + ExpandConstant('{commonappdata}\Matinee\logs\install.log')
      + ', correct the error and run the installer again.';
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
  begin
    if SuppressibleMsgBox('Also delete the Matinee data folder (database, metadata, settings)?'
      + #13#10 + ExpandConstant('{commonappdata}\Matinee'),
      mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES then
      DelTree(ExpandConstant('{commonappdata}\Matinee'), True, True, True);
  end;
end;
