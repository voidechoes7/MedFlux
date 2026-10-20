param(
  [switch]$Clean,
  [switch]$SkipInstaller
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:DART_DISABLE_ANALYTICS = 'true'

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$ArtifactRoot = Join-Path $ProjectRoot 'artifacts\windows'
$LogPath = Join-Path $ArtifactRoot 'build.log'
$VersionMatch = Select-String -Path (Join-Path $ProjectRoot 'pubspec.yaml') -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)'
if (-not $VersionMatch) { throw 'Could not read application version from pubspec.yaml.' }
$AppVersion = $VersionMatch.Matches[0].Groups[1].Value
$ReleaseOutput = Join-Path $ArtifactRoot "NEO-QBANK-Windows-$AppVersion-x64"
$ReleaseZip = Join-Path $ArtifactRoot "NEO-QBANK-Windows-$AppVersion-x64.zip"

New-Item -ItemType Directory -Force -Path $ArtifactRoot | Out-Null
Start-Transcript -Path $LogPath -Force | Out-Null

function Invoke-Checked {
  param(
    [Parameter(Mandatory = $true)][string]$Label,
    [Parameter(Mandatory = $true)][scriptblock]$Command
  )
  Write-Host "`n==> $Label" -ForegroundColor Cyan
  & $Command
  if ($LASTEXITCODE -ne 0) {
    throw "$Label failed with exit code $LASTEXITCODE. See $LogPath"
  }
}

try {
  if (-not [Environment]::Is64BitOperatingSystem) {
    throw 'NEO-QBANK requires 64-bit Windows 11.'
  }
  if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter was not found in PATH. Complete steps 1-3 in docs\WINDOWS_BUILD_GUIDE.md.'
  }

  Set-Location $ProjectRoot
  Invoke-Checked 'Confirm Flutter installation' { flutter --version }
  Invoke-Checked 'Disable Flutter analytics' { flutter config --no-analytics }
  Invoke-Checked 'Enable Windows desktop support' { flutter config --enable-windows-desktop }
  Invoke-Checked 'Inspect Windows compiler dependencies' { flutter doctor -v }

  if (-not (Test-Path (Join-Path $ProjectRoot 'windows\CMakeLists.txt'))) {
    Invoke-Checked 'Generate the Windows runner' {
      flutter create '--platforms=windows' '--project-name=neo_qbank' '--org=com.private' .
    }
  }

  # `flutter create` adds its default MyApp widget test when generating a
  # missing platform runner. This project has its own application class and
  # maintained test suite, so remove only that known generated placeholder.
  $GeneratedWidgetTest = Join-Path $ProjectRoot 'test\widget_test.dart'
  if (Test-Path $GeneratedWidgetTest) {
    $GeneratedTestText = Get-Content -Raw $GeneratedWidgetTest
    if ($GeneratedTestText.Contains('MyApp')) {
      Remove-Item -Force $GeneratedWidgetTest
    }
  }

  $IconSource = Join-Path $ProjectRoot 'assets\branding\neo_qbank_icon.ico'
  $IconTarget = Join-Path $ProjectRoot 'windows\runner\resources\app_icon.ico'
  if ((Test-Path $IconSource) -and (Test-Path (Split-Path $IconTarget))) {
    Copy-Item -Force $IconSource $IconTarget
  }

  $RunnerResource = Join-Path $ProjectRoot 'windows\runner\Runner.rc'
  if (Test-Path $RunnerResource) {
    $ResourceText = Get-Content -Raw $RunnerResource
    $ResourceText = $ResourceText.Replace('VALUE "FileDescription", "neo_qbank"', 'VALUE "FileDescription", "NEO-QBANK"')
    $ResourceText = $ResourceText.Replace('VALUE "ProductName", "neo_qbank"', 'VALUE "ProductName", "NEO-QBANK"')
    Set-Content -Path $RunnerResource -Value $ResourceText -Encoding UTF8
  }

  $RunnerMain = Join-Path $ProjectRoot 'windows\runner\main.cpp'
  if (Test-Path $RunnerMain) {
    $MainText = Get-Content -Raw $RunnerMain
    $MainText = $MainText.Replace('L"neo_qbank"', 'L"NEO-QBANK"')
    Set-Content -Path $RunnerMain -Value $MainText -Encoding UTF8
  }

  if ($Clean) {
    Invoke-Checked 'Clean earlier Flutter outputs' { flutter clean }
  }
  Invoke-Checked 'Resolve Flutter packages' { flutter pub get }
  Invoke-Checked 'Run static analysis' { flutter analyze }
  Invoke-Checked 'Run automated tests' { flutter test }
  Invoke-Checked 'Compile the Windows x64 release' { flutter build windows --release }

  $BuildRelease = Join-Path $ProjectRoot 'build\windows\x64\runner\Release'
  if (-not (Test-Path $BuildRelease)) {
    $BuildRelease = Join-Path $ProjectRoot 'build\windows\runner\Release'
  }
  if (-not (Test-Path (Join-Path $BuildRelease 'neo_qbank.exe'))) {
    throw 'Flutter reported success, but neo_qbank.exe was not found.'
  }

  if (Test-Path $ReleaseOutput) {
    Remove-Item -Recurse -Force $ReleaseOutput
  }
  New-Item -ItemType Directory -Force -Path $ReleaseOutput | Out-Null
  Copy-Item -Recurse -Force (Join-Path $BuildRelease '*') $ReleaseOutput
  if (Test-Path $ReleaseZip) {
    Remove-Item -Force $ReleaseZip
  }
  Compress-Archive -Path (Join-Path $ReleaseOutput '*') -DestinationPath $ReleaseZip -CompressionLevel Optimal

  if (-not $SkipInstaller) {
    $Iscc = (Get-Command ISCC.exe -ErrorAction SilentlyContinue).Source
    if (-not $Iscc) {
      $Candidate = Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'
      if (Test-Path $Candidate) { $Iscc = $Candidate }
    }
    if ($Iscc) {
      $env:NEO_QBANK_RELEASE_DIR = $BuildRelease
      $env:NEO_QBANK_OUTPUT_DIR = $ArtifactRoot
      $env:NEO_QBANK_APP_VERSION = $AppVersion
      Invoke-Checked 'Create the Windows installer' {
        & $Iscc (Join-Path $ProjectRoot 'packaging\windows\neo_qbank.iss')
      }
    } else {
      Write-Warning 'Inno Setup 6 was not found. The portable release ZIP was created; install Inno Setup and rerun to create Setup.exe.'
    }
  }

  Write-Host "`nBuild completed." -ForegroundColor Green
  Write-Host "Portable folder: $ReleaseOutput"
  Write-Host "Portable ZIP:    $ReleaseZip"
  $Installer = Join-Path $ArtifactRoot "NEO-QBANK-Setup-$AppVersion-x64.exe"
  if (Test-Path $Installer) { Write-Host "Installer:       $Installer" }
  Write-Host "Build log:       $LogPath"
} catch {
  Write-Host "`nBUILD FAILED: $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "Send the build.log file after removing any private Windows username from paths." -ForegroundColor Yellow
  exit 1
} finally {
  Stop-Transcript | Out-Null
}
