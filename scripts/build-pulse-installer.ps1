param(
    [string]$RuntimeDir = "",
    [string]$IsccPath = ""
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$cmakeText = Get-Content -LiteralPath (Join-Path $repoRoot "CMakeLists.txt") -Raw
if ($cmakeText -notmatch 'project\(ApexSenseBridge\s+VERSION\s+([0-9]+\.[0-9]+\.[0-9]+)') {
    throw "Could not read the project version from CMakeLists.txt"
}
$version = $Matches[1]
$releaseLabel = "$version-pulse"
if ([string]::IsNullOrWhiteSpace($RuntimeDir)) {
    $RuntimeDir = Join-Path $repoRoot "dist\runtime-$releaseLabel"
    & (Join-Path $PSScriptRoot "build-pulse-runtime.ps1") -RuntimeDir $RuntimeDir
}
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
$stage = Join-Path $repoRoot "dist\stage"
$runtimeFull = [System.IO.Path]::GetFullPath($RuntimeDir).TrimEnd('\')
$stageFull = [System.IO.Path]::GetFullPath($stage).TrimEnd('\')
if ($runtimeFull -eq $stageFull -or
    $runtimeFull.StartsWith($stageFull + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw "RuntimeDir must not be dist\stage (stage is rebuilt from RuntimeDir): $RuntimeDir"
}
$required = @(
    "ApexSenseBridge.exe",
    "ApexSenseBridgeControl.exe",
    "ApexSenseBridgeTray.exe",
    "ApexSenseBridgeTray.exe.config",
    "ApexSenseBridgePulse.exe",
    "libVIIPER.dll",
    "viiper.exe",
    "Install-Drivers.ps1",
    "Install-Drivers.cmd",
    "README-PULSE.txt",
    "README-PORTABLE.txt",
    "Start-ApexSenseBridge.cmd",
    "Data\supported_games.json",
    "Data\pulse_routes.json",
    "Drivers\USBip-0.9.8.0-x64.exe",
    "Drivers\HidHide_1.5.230_x64.exe",
    "Resources\app.ico",
    "Resources\logo.png",
    "Licenses\ApexSenseBridge-LICENSE.txt",
    "Licenses\LICENSE-GPL-3.0.txt",
    "Licenses\THIRD_PARTY_NOTICES.md",
    "Licenses\driver-manifest.json",
    "Licenses\VIIPER-LICENSE.txt",
    "Licenses\VIIPER-SOURCE.txt",
    "Licenses\VIIPER-v0.9.0-asb.patch",
    "Docs\AUDIO-ASSIST.md",
    "Docs\RELEASE_NOTES_$version.md"
)
foreach ($relative in $required) {
    $path = Join-Path $RuntimeDir $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "RuntimeDir is missing required file: $relative"
    }
}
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