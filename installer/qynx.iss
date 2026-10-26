#define AppVersion GetEnv('QYNX_VERSION')
[Setup]
AppId=QYNX.QBank.Desktop
AppName=QYNX QBank
AppVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\QYNXQBank
DefaultGroupName=QYNX QBank
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\windows-installer
OutputBaseFilename=QYNX-QBank-{#AppVersion}-Windows-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
UninstallDisplayIcon={app}\QYNXQBank.exe
[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\QYNX QBank"; Filename: "{app}\QYNXQBank.exe"
Name: "{autodesktop}\QYNX QBank"; Filename: "{app}\QYNXQBank.exe"
