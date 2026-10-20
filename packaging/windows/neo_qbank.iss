#define AppName "NEO-QBANK"
#define AppVersion GetEnv("NEO_QBANK_APP_VERSION")
#define AppPublisher "NEO-QBANK"
#define AppExeName "neo_qbank.exe"
#define SourceDir GetEnv("NEO_QBANK_RELEASE_DIR")
#define OutputDir GetEnv("NEO_QBANK_OUTPUT_DIR")

[Setup]
AppId={{2F3E6C28-1E22-49D4-9BF5-79C6E18D4C3A}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={localappdata}\Programs\NEO-QBANK
DefaultGroupName=NEO-QBANK
DisableProgramGroupPage=yes
OutputDir={#OutputDir}
OutputBaseFilename=NEO-QBANK-Setup-{#AppVersion}-x64
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\{#AppExeName}
CloseApplications=yes
RestartApplications=no
SetupLogging=yes
MinVersion=10.0.22000
AppMutex=NEO-QBANK-Desktop-2F3E6C28

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\NEO-QBANK"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\NEO-QBANK"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Launch NEO-QBANK"; Flags: nowait postinstall skipifsilent
