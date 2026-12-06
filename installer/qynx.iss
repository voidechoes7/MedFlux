#define AppVersion GetEnv('QYNX_VERSION')
[Setup]
AppId=QYNX.QBank.Desktop
AppName=MedFlux
AppVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\QYNXQBank
DefaultGroupName=MedFlux
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\windows-installer
OutputBaseFilename=MedFlux-{#AppVersion}-Windows-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
SetupIconFile=..\windows\runner\resources\app_icon.ico
CloseApplications=yes
RestartApplications=no
UninstallDisplayIcon={app}\QYNXQBank.exe
[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\MedFlux"; Filename: "{app}\QYNXQBank.exe"
Name: "{autodesktop}\MedFlux"; Filename: "{app}\QYNXQBank.exe"
