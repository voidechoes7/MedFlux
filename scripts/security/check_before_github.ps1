$ErrorActionPreference = "Stop"

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Error "Git is not installed or is not on PATH."
}

$repositoryRoot = (git rev-parse --show-toplevel 2>$null)
if (-not $repositoryRoot) {
    Write-Error "Run this script from inside the NEO-QBANK Git repository."
}

Set-Location $repositoryRoot

$candidateFiles = @(git ls-files --cached --others --exclude-standard)
$blockedExtensions = @(
    ".7z", ".aab", ".apk", ".db", ".exe", ".jks", ".key",
    ".keystore", ".msbackup", ".msix", ".neobackup", ".p12",
    ".pem", ".pfx"
)
$blockedNames = @(
    ".env", "google-services.json", "GoogleService-Info.plist",
    "key.properties"
)
$blockedFragments = @(
    "BEGIN OPENSSH PRIVATE KEY", "BEGIN PRIVATE KEY",
    "service_role"
)
$textExtensions = @(
    ".dart", ".json", ".md", ".ps1", ".py", ".sql", ".svg",
    ".txt", ".yaml", ".yml"
)
$problems = New-Object System.Collections.Generic.List[string]

foreach ($relativePath in $candidateFiles) {
    $fullPath = Join-Path $repositoryRoot $relativePath
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        continue
    }

    $file = Get-Item -LiteralPath $fullPath
    $extension = $file.Extension.ToLowerInvariant()

    if ($blockedNames -contains $file.Name) {
        $problems.Add("Blocked credential/config filename: $relativePath")
    }
    if ($blockedExtensions -contains $extension) {
        $problems.Add("Blocked private/binary extension: $relativePath")
    }
    if ($file.Length -gt 52428800) {
        $problems.Add("File exceeds the 50 MB safety limit: $relativePath")
    }

    $isSafetyScript = $relativePath.Replace("\", "/") -eq `
        "scripts/security/check_before_github.ps1"
    if (-not $isSafetyScript -and
        ($textExtensions -contains $extension) -and
        ($file.Length -lt 2097152)) {
        foreach ($fragment in $blockedFragments) {
            if (Select-String -LiteralPath $fullPath -SimpleMatch $fragment -Quiet) {
                $problems.Add("Possible secret '$fragment' in: $relativePath")
            }
        }
    }
}

if ($problems.Count -gt 0) {
    Write-Host "GitHub safety check FAILED:" -ForegroundColor Red
    $problems | Sort-Object -Unique | ForEach-Object { Write-Host "  - $_" }
    exit 1
}

Write-Host "GitHub safety check passed." -ForegroundColor Green
Write-Host "No private database, backup, installer, signing key, or obvious credential was found."
