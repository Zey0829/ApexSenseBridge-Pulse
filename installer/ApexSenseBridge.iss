; ApexSenseBridge Pulse - one-click installer (Inno Setup 6)
; Build with scripts\build-pulse-installer.ps1.

#define AppName "ApexSenseBridge Pulse"
#define AppVersion "1.3.0"
#define AppReleaseLabel "1.3.0-pulse"
#define AppPublisher "ApexSenseBridge contributors"
#define AppId "{{B7F1D4E2-3C8A-4A64-9F6E-2A5C4E6D8F01}"
#ifndef StageDir
  #define StageDir "..\dist\stage"
#endif

[Setup]
AppId={#AppId}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppReleaseLabel}
VersionInfoVersion={#AppVersion}.0
VersionInfoProductVersion={#AppVersion}
VersionInfoProductTextVersion={#AppReleaseLabel}
VersionInfoTextVersion={#AppReleaseLabel}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\ApexSenseBridge-Pulse
DefaultGroupName=ApexSenseBridge Pulse
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.18362
PrivilegesRequired=admin
Compression=lzma2/ultra64
SolidCompression=yes
OutputDir=..\dist
OutputBaseFilename=ApexSenseBridge-Pulse-Setup-{#AppReleaseLabel}
SetupLogging=yes
CloseApplications=yes
RestartApplications=no
RestartIfNeededByRun=no
UninstallDisplayIcon={app}\Resources\app.ico
SetupIconFile=..\assets\app.ico
LicenseFile=..\LICENSE
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut for ApexSenseBridge Pulse"; GroupDescription: "Shortcuts:"
Name: "startwithwindows"; Description: "Start ApexSenseBridge Pulse in the background when Windows starts (recommended)"; GroupDescription: "Startup:"
Name: "officialservice"; Description: "Start Flydigi Space Station Service at boot for official racing-game triggers (recommended if Space Station is installed)"; GroupDescription: "Startup:"

[Files]
Source: "{#StageDir}\ApexSenseBridge.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\ApexSenseBridgeControl.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\ApexSenseBridgeTray.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\ApexSenseBridgeTray.exe.config"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\ApexSenseBridgePulse.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\libVIIPER.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\viiper.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\Install-Drivers.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\Install-Drivers.cmd"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\README-PULSE.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\Resources\*"; DestDir: "{app}\Resources"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\Data\*"; DestDir: "{app}\Data"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\Docs\*"; DestDir: "{app}\Docs"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\Licenses\*"; DestDir: "{app}\Licenses"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\Drivers\*"; DestDir: "{app}\Drivers"; Flags: ignoreversion recursesubdirs createallsubdirs

[Registry]
Root: HKLM64; Subkey: "SOFTWARE\ApexSenseBridge"; ValueType: string; ValueName: "InstallPath"; ValueData: "{app}"; Flags: uninsdeletekey; Check: ShouldWriteRegistry
Root: HKLM64; Subkey: "SOFTWARE\ApexSenseBridge"; ValueType: string; ValueName: "ExecutablePath"; ValueData: "{app}\ApexSenseBridge.exe"; Check: ShouldWriteRegistry
Root: HKLM64; Subkey: "SOFTWARE\ApexSenseBridge"; ValueType: string; ValueName: "ControlPanelPath"; ValueData: "{app}\ApexSenseBridgeControl.exe"; Check: ShouldWriteRegistry
Root: HKLM64; Subkey: "SOFTWARE\ApexSenseBridge"; ValueType: string; ValueName: "TrayExecutablePath"; ValueData: "{app}\ApexSenseBridgeTray.exe"; Check: ShouldWriteRegistry
Root: HKLM64; Subkey: "SOFTWARE\ApexSenseBridge"; ValueType: string; ValueName: "LauncherExecutablePath"; ValueData: "{app}\ApexSenseBridgePulse.exe"; Check: ShouldWriteRegistry
Root: HKLM64; Subkey: "SOFTWARE\ApexSenseBridge"; ValueType: string; ValueName: "Version"; ValueData: "{#AppVersion}"; Check: ShouldWriteRegistry

[Icons]
Name: "{group}\ApexSenseBridge Pulse"; Filename: "{app}\ApexSenseBridgePulse.exe"; WorkingDir: "{app}"; IconFilename: "{app}\Resources\app.ico"; Check: ShouldWriteRegistry
Name: "{group}\ApexSenseBridge Pulse (Advanced Tray)"; Filename: "{app}\ApexSenseBridgeTray.exe"; Parameters: "--show"; WorkingDir: "{app}"; IconFilename: "{app}\Resources\app.ico"; Check: ShouldWriteRegistry
Name: "{group}\Uninstall ApexSenseBridge Pulse"; Filename: "{uninstallexe}"; Check: ShouldWriteRegistry
Name: "{commondesktop}\ApexSenseBridge Pulse"; Filename: "{app}\ApexSenseBridgePulse.exe"; WorkingDir: "{app}"; IconFilename: "{app}\Resources\app.ico"; Tasks: desktopicon; Check: ShouldWriteRegistry
Name: "{commonstartup}\ApexSenseBridge Pulse"; Filename: "{app}\ApexSenseBridgePulse.exe"; Parameters: "--background"; WorkingDir: "{app}"; IconFilename: "{app}\Resources\app.ico"; Tasks: startwithwindows; Check: ShouldWriteRegistry

[Run]
Filename: "{app}\ApexSenseBridgePulse.exe"; Parameters: "--configure"; StatusMsg: "Configuring automatic game routing..."; Flags: runhidden waituntilterminated; Check: ShouldRunPostInstall
Filename: "{app}\ApexSenseBridgePulse.exe"; Parameters: "--install-task"; StatusMsg: "Registering official service startup..."; Flags: runhidden waituntilterminated; Tasks: officialservice; Check: ShouldRunPostInstall
Filename: "{app}\ApexSenseBridgePulse.exe"; Parameters: "--background"; Flags: runhidden nowait; Check: ShouldLaunchBackground
Filename: "{app}\ApexSenseBridgePulse.exe"; Description: "Launch ApexSenseBridge Pulse"; Flags: postinstall nowait skipifsilent; Check: ShouldLaunchBackground

[UninstallRun]
Filename: "{app}\ApexSenseBridgePulse.exe"; Parameters: "--shutdown"; Flags: runhidden waituntilterminated skipifdoesntexist; RunOnceId: "PulseShutdown"
Filename: "{app}\ApexSenseBridgePulse.exe"; Parameters: "--remove-task"; Flags: runhidden waituntilterminated skipifdoesntexist; RunOnceId: "PulseRemoveTask"

[UninstallDelete]
Type: files; Name: "{app}\driver-install.log"
Type: files; Name: "{app}\driver-install.result"
Type: files; Name: "{app}\usbip-upstream.log"

[Code]
var
  DriversWereReady: Boolean;
  DriverInstallFailed: Boolean;

function IsTestMode(): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
  begin
    if CompareText(ParamStr(I), '/TESTMODE') = 0 then
    begin
      Result := True;
      Exit;
    end;
  end;
end;

function DriversReady(): Boolean;
var
  UsbipVersion, HidHideVersion: String;
begin
  Result := False;
  if not RegQueryStringValue(HKLM64, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{199505b0-b93d-4521-a8c7-897818e0205a}_is1', 'DisplayVersion', UsbipVersion) then Exit;
  if CompareText(Trim(UsbipVersion), '0.9.8.0') <> 0 then Exit;
  if not RegKeyExists(HKLM64, 'SYSTEM\CurrentControlSet\Services\usbip2_ude') then Exit;
  if not RegKeyExists(HKLM64, 'SYSTEM\CurrentControlSet\Services\usbip2_filter') then Exit;
  if not RegQueryStringValue(HKLM64, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{01E0AB21-D1CC-42B4-9DFF-84FFE4F26DAF}', 'DisplayVersion', HidHideVersion) then Exit;
  if CompareText(Trim(HidHideVersion), '1.5.230') <> 0 then Exit;
  if not RegKeyExists(HKLM64, 'SYSTEM\CurrentControlSet\Services\HidHide') then Exit;
  Result := True;
end;

function InitializeSetup(): Boolean;
begin
  DriversWereReady := DriversReady();
  DriverInstallFailed := False;
  Result := True;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
  Args: String;
begin
  if CurStep = ssPostInstall then
  begin
    if (not IsTestMode()) and (not DriversWereReady) then
    begin
      try
        WizardForm.StatusLabel.Caption := 'Installing controller drivers (usbip-win2 and HidHide)...';
        WizardForm.Refresh;
      except
      end;
      Args := '-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' +
        ExpandConstant('{app}\Install-Drivers.ps1') + '"';
      if (not Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'), Args,
                   ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, ResultCode)) or
         (ResultCode <> 0) then
      begin
        DriverInstallFailed := True;
        MsgBox('Controller driver setup did not complete (exit code ' + IntToStr(ResultCode) + ').' +
               Chr(13) + Chr(10) + Chr(13) + Chr(10) +
               'See ' + ExpandConstant('{app}\driver-install.log') +
               ' for details. The app files are installed; fix the driver issue and run ApexSenseBridge Pulse again.',
               mbError, MB_OK);
      end;
    end;
  end;
end;

function ShouldRunPostInstall(): Boolean;
begin
  Result := (not IsTestMode()) and (not DriverInstallFailed);
end;

function ShouldLaunchBackground(): Boolean;
begin
  Result := (not IsTestMode()) and (not DriverInstallFailed) and DriversWereReady;
end;

function ShouldWriteRegistry(): Boolean;
begin
  Result := not IsTestMode();
end;

function NeedRestart(): Boolean;
begin
  Result := (not IsTestMode()) and (not DriversWereReady) and (not DriverInstallFailed);
end;
