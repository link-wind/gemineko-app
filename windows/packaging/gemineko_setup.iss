; GemiNeko Windows x64 Installer Script (Inno Setup 6)
; Zero built-in sources, self-contained with MSVC runtime, sqlite3, and libmpv.

#ifndef MyAppVersion
  #define MyAppVersion "0.1.3"
#endif
#ifndef MyBuildNumber
  #define MyBuildNumber "4"
#endif
#ifndef MySourceDir
  #define MySourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef MyOutputDir
  #define MyOutputDir "..\..\dist"
#endif
#ifndef MyOutputBaseFilename
  #define MyOutputBaseFilename "GemiNeko-windows-x64-setup"
#endif

[Setup]
AppId={{B7E4F2C1-8D3A-4E91-9A56-3F2B7C8D4E10}
AppName=GemiNeko
AppVersion={#MyAppVersion}
AppVerName=GemiNeko {#MyAppVersion}
AppPublisher=GemiNeko
AppPublisherURL=https://github.com/link-wind/gemineko-app
AppSupportURL=https://github.com/link-wind/gemineko-app/issues
VersionInfoVersion={#MyAppVersion}.{#MyBuildNumber}
DefaultDirName={autopf}\GemiNeko
DefaultGroupName=GemiNeko
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#MyOutputDir}
OutputBaseFilename={#MyOutputBaseFilename}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\GemiNeko.exe
UninstallDisplayName=GemiNeko
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#MySourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\GemiNeko"; Filename: "{app}\GemiNeko.exe"
Name: "{autodesktop}\GemiNeko"; Filename: "{app}\GemiNeko.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\GemiNeko.exe"; Description: "{cm:LaunchProgram,GemiNeko}"; Flags: nowait postinstall skipifsilent
