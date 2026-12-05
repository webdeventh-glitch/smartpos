; Inno Setup Script for Smart POS Enterprise
; Automatically compiles the complete professional Windows Installation Wizard

#define MyAppName "Smart POS Enterprise"
#ifndef MyAppVersion
#define MyAppVersion "1.3.3"
#endif
#define MyAppPublisher "Webdeventh"
#define MyAppURL "https://webpixels.net"
#define MyAppExeName "SmartPOS.exe"

[Setup]
AppId={{8B3A1C74-9F22-4D3B-BA61-55E8D88A1A2B}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} v{#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\Smart POS Enterprise
DefaultGroupName=Smart POS Enterprise
AllowNoIcons=yes
OutputDir=..\installer_output
OutputBaseFilename=SmartPOS_Enterprise_Setup_v{#MyAppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
WizardImageFile=wizard_image.bmp
WizardSmallImageFile=wizard_small_image.bmp
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "firewall"; Description: "Configure Windows Firewall for LAN multi-counter access (Administrator installs)"; Flags: unchecked; GroupDescription: "Network Options:"; Check: IsAdminInstallMode
Name: "cleaninstall"; Description: "Fresh installation (Clear existing database and launch First-Time Setup Wizard)"; Flags: unchecked dontinheritcheck; GroupDescription: "Setup Options:"

[Files]
; Copy all build release output files (including SmartPOS.exe, sqlite3.dll, data/app.so)
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Excludes: "desktop_starter.exe,pos.exe,native_assets.json,*-debug.dll"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon; IconFilename: "{app}\{#MyAppExeName}"

[Run]
Filename: "netsh.exe"; Parameters: "advfirewall firewall add rule name=""Smart POS LAN Access"" dir=in action=allow protocol=TCP localport=3307,8080 profile=any"; Tasks: firewall; Flags: runhidden; StatusMsg: "Configuring Windows Firewall for local network multi-counter access..."; Check: IsAdminInstallMode
Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall skipifsilent runasoriginaluser

[UninstallRun]
Filename: "netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Smart POS LAN Access"""; Flags: runhidden; RunOnceId: "DelFirewallRule"; Check: IsAdminInstallMode

[Code]
procedure CurStepChanged(CurStep: TSetupStep);
var
  DataDir: String;
begin
  if CurStep = ssPostInstall then
  begin
    { Never delete customer database during silent/auto upgrades }
    if (not WizardSilent()) and WizardIsTaskSelected('cleaninstall') then
    begin
      DataDir := ExpandConstant('{localappdata}\SmartPOS');
      if DirExists(DataDir) then
      begin
        if MsgBox('WARNING: You selected "Fresh installation". This will permanently delete existing Smart POS databases and settings on this PC. Continue?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        begin
          DelTree(DataDir, True, True, True);
        end;
      end;
    end;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
  begin
    if MsgBox('Do you want to completely remove all local Smart POS databases, cache, and settings?', mbConfirmation, MB_YESNO) = IDYES then
    begin
      DelTree(ExpandConstant('{localappdata}\SmartPOS'), True, True, True);
    end;
  end;
end;
