param(
    [Parameter(Mandatory = $true)]
    [string]$RuntimeDir,
    [string]$IsccPath = ""
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($IsccPath)) {
    $candidates = @(
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe",
        (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $IsccPath = $candidate
            break
        }
    }
}
if ([string]::IsNullOrWhiteSpace($IsccPath) -or -not (Test-Path -LiteralPath $IsccPath -PathType Leaf)) {
    throw "ISCC.exe not found. Install Inno Setup 6 or pass -IsccPath."
}
if (-not (Test-Path -LiteralPath $RuntimeDir -PathType Container)) {
    throw "RuntimeDir does not exist: $RuntimeDir"
}
$required = @(
    "ApexSenseBridge.exe",
    "ApexSenseBridgeControl.exe",
    "ApexSenseBridgeTray.exe",
    "ApexSenseBridgePulse.exe",
    "libVIIPER.dll",
    "viiper.exe",
    "Install-Drivers.ps1",
    "Data\supported_games.json",
    "Data\pulse_routes.json",
    "Drivers\USBip-0.9.8.0-x64.exe",
    "Drivers\HidHide_1.5.230_x64.exe",
    "Resources\app.ico"
)
foreach ($relative in $required) {
    $path = Join-Path $RuntimeDir $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "RuntimeDir is missing required file: $relative"
    }
}
$stage = Join-Path $repoRoot "dist\stage"
if (Test-Path -LiteralPath $stage) {
    Remove-Item -LiteralPath $stage -Recurse -Force
}
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Copy-Item -Path (Join-Path $RuntimeDir "*") -Destination $stage -Recurse -Force
# Keep the repository copies of the routing rules and quick-start text authoritative.
Copy-Item -LiteralPath (Join-Path $repoRoot "data\pulse_routes.json") -Destination (Join-Path $stage "Data\pulse_routes.json") -Force
Copy-Item -LiteralPath (Join-Path $repoRoot "portable\README-PULSE.txt") -Destination (Join-Path $stage "README-PULSE.txt") -Force
Copy-Item -LiteralPath (Join-Path $repoRoot "LICENSE") -Destination (Join-Path $stage "Licenses\ApexSenseBridge-LICENSE.txt") -Force
Copy-Item -LiteralPath (Join-Path $repoRoot "THIRD_PARTY_NOTICES.md") -Destination (Join-Path $stage "Licenses\THIRD_PARTY_NOTICES.md") -Force
& $IsccPath (Join-Path $repoRoot "installer\ApexSenseBridge.iss")
if ($LASTEXITCODE -ne 0) {
    throw "Inno Setup compilation failed with exit code $LASTEXITCODE"
}
Get-ChildItem -LiteralPath (Join-Path $repoRoot "dist") -File |
    Where-Object { $_.Name -like "ApexSenseBridge-Pulse-Setup-*.exe" } |
    Select-Object FullName, Length