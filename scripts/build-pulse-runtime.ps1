param(
    [string]$RuntimeDir = ""
)

$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$releaseDir = Join-Path $projectRoot "build-win\Release"
$distDir = Join-Path $projectRoot "dist"

function Fail([string]$Message) {
    throw "ApexSenseBridge Pulse runtime: $Message"
}

function Copy-RequiredFile([string]$Source, [string]$Destination) {
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        Fail "required file is missing: $Source"
    }
    $destinationDirectory = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $destinationDirectory)) {
        New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
    }
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
}

function Resolve-InputFile([string[]]$Candidates, [string]$Label) {
    foreach ($candidate in $Candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and
            (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return $candidate
        }
    }
    Fail "required input is missing: $Label (checked: $($Candidates -join '; '))"
}

$cmakeText = Get-Content -LiteralPath (Join-Path $projectRoot "CMakeLists.txt") -Raw
if ($cmakeText -notmatch 'project\(ApexSenseBridge\s+VERSION\s+([0-9]+\.[0-9]+\.[0-9]+)') {
    Fail "could not read the project version from CMakeLists.txt"
}
$version = $Matches[1]
$releaseLabel = "$version-pulse"

if ([string]::IsNullOrWhiteSpace($RuntimeDir)) {
    $RuntimeDir = Join-Path $distDir "runtime-$releaseLabel"
}
$RuntimeDir = [System.IO.Path]::GetFullPath($RuntimeDir)
if (Test-Path -LiteralPath $RuntimeDir) {
    $distFull = [System.IO.Path]::GetFullPath($distDir).TrimEnd('\')
    $runtimeFull = $RuntimeDir.TrimEnd('\')
    if (-not $runtimeFull.StartsWith($distFull + '\', [StringComparison]::OrdinalIgnoreCase)) {
        Fail "refusing to replace unexpected runtime path: $RuntimeDir"
    }
    Remove-Item -LiteralPath $RuntimeDir -Recurse -Force
}
New-Item -ItemType Directory -Path $RuntimeDir -Force | Out-Null
foreach ($directory in @("Data", "Docs", "Drivers", "Licenses", "Resources")) {
    New-Item -ItemType Directory -Path (Join-Path $RuntimeDir $directory) -Force | Out-Null
}

$viiperPins = [ordered]@{
    "libVIIPER.dll" = "4A7347425E17ED1AE86C2911C7736FD320547E69BF4BC84D3B0598B12D4D5D1A"
    "viiper.exe" = "C415B8E89C28CD99EA90252309F7494C52B03AB8B93F9992F22B7590A9F18415"
    "VIIPER-LICENSE.txt" = "F24EE094842DC3347A7A06B71373573CE18F6DCB935C81E95623723EE22E6CA6"
    "VIIPER-SOURCE.txt" = "9B8AD60E08E4FD95844FB5703E9C759A93BDFF9E54895D32D137C9FC4EC53781"
    "VIIPER-v0.9.0-asb.patch" = "245614B86D0312FD71528C2E84B8CE0E8F695766244E5343C9F528600B1BDF18"
}
$viiperDir = Join-Path $distDir "viiper-0.9.0"

foreach ($name in @(
    "ApexSenseBridge.exe",
    "ApexSenseBridgeControl.exe",
    "ApexSenseBridgeTray.exe",
    "ApexSenseBridgeTray.exe.config",
    "ApexSenseBridgePulse.exe"
)) {
    Copy-RequiredFile (Join-Path $releaseDir $name) (Join-Path $RuntimeDir $name)
}

foreach ($name in $viiperPins.Keys) {
    $source = Resolve-InputFile @(
        (Join-Path $releaseDir $name),
        (Join-Path $viiperDir $name)
    ) "$name (v0.9.0-asb3 prebuilt; place the upstream release's libVIIPER/viiper license files in dist\viiper-0.9.0)"
    $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    if ($hash -ne $viiperPins[$name]) {
        Fail "$name SHA-256 $hash does not match the pinned v0.9.0-asb3 value $($viiperPins[$name]) (source: $source)"
    }
    $destination = if ($name.EndsWith(".txt") -or $name.EndsWith(".patch")) {
        Join-Path $RuntimeDir "Licenses\$name"
    } else {
        Join-Path $RuntimeDir $name
    }
    Copy-RequiredFile $source $destination
}

foreach ($name in @("pulse_routes.json", "supported_games.json")) {
    Copy-RequiredFile (Join-Path $projectRoot "data\$name") (Join-Path $RuntimeDir "Data\$name")
}

Copy-RequiredFile (Join-Path $projectRoot "docs\audio-assist.md") `
    (Join-Path $RuntimeDir "Docs\AUDIO-ASSIST.md")
foreach ($name in @(
    "APEX6_DUALSENSE_VALIDATION.md",
    "RELEASE_NOTES_1.2.0.md",
    "RELEASE_NOTES_1.2.1.md",
    "RELEASE_NOTES_$version.md"
)) {
    Copy-RequiredFile (Join-Path $projectRoot $name) (Join-Path $RuntimeDir "Docs\$name")
}
foreach ($name in @("RELEASE_NOTES_1.0.0.md", "RELEASE_NOTES_1.1.0.md")) {
    $legacy = Join-Path $distDir "stage\Docs\$name"
    if (Test-Path -LiteralPath $legacy -PathType Leaf) {
        Copy-Item -LiteralPath $legacy -Destination (Join-Path $RuntimeDir "Docs\$name") -Force
    }
}

Copy-RequiredFile (Join-Path $projectRoot "LICENSE") `
    (Join-Path $RuntimeDir "Licenses\ApexSenseBridge-LICENSE.txt")
Copy-RequiredFile (Join-Path $projectRoot "LICENSE-GPL-3.0.txt") `
    (Join-Path $RuntimeDir "Licenses\LICENSE-GPL-3.0.txt")
Copy-RequiredFile (Join-Path $projectRoot "THIRD_PARTY_NOTICES.md") `
    (Join-Path $RuntimeDir "Licenses\THIRD_PARTY_NOTICES.md")
Copy-RequiredFile (Join-Path $projectRoot "installer\driver-manifest.json") `
    (Join-Path $RuntimeDir "Licenses\driver-manifest.json")
foreach ($name in @("HIDHIDE-LICENSE.txt", "USBIP-WIN2-LICENSE.txt")) {
    $source = Resolve-InputFile @(
        (Join-Path $distDir "stage\Licenses\$name"),
        (Join-Path $projectRoot "third_party\prerequisites\$name")
    ) $name
    Copy-RequiredFile $source (Join-Path $RuntimeDir "Licenses\$name")
}

foreach ($name in @(
    "USBip-0.9.8.0-x64.exe",
    "HidHide_1.5.230_x64.exe",
    "USBIP-WIN2-LICENSE.txt",
    "HIDHIDE-LICENSE.txt"
)) {
    $source = Resolve-InputFile @(
        (Join-Path $projectRoot "third_party\prerequisites\$name"),
        (Join-Path $distDir "stage\Drivers\$name")
    ) $name
    Copy-RequiredFile $source (Join-Path $RuntimeDir "Drivers\$name")
}

$driverManifest = Get-Content -LiteralPath (Join-Path $projectRoot "installer\driver-manifest.json") -Raw |
    ConvertFrom-Json
foreach ($package in @($driverManifest.'usbip-win2', $driverManifest.HidHide)) {
    $packaged = Join-Path $RuntimeDir ("Drivers\" + $package.installer)
    if ((Get-FileHash -LiteralPath $packaged -Algorithm SHA256).Hash -ne $package.sha256) {
        Fail "$($package.installer) does not match the SHA-256 pinned in installer\driver-manifest.json"
    }
}

foreach ($name in @(
    "Install-Drivers.cmd",
    "Install-Drivers.ps1",
    "README-PORTABLE.txt",
    "README-PULSE.txt",
    "Start-ApexSenseBridge.cmd"
)) {
    Copy-RequiredFile (Join-Path $projectRoot "portable\$name") (Join-Path $RuntimeDir $name)
}
Copy-RequiredFile (Join-Path $projectRoot "assets\app.ico") (Join-Path $RuntimeDir "Resources\app.ico")
Copy-RequiredFile (Join-Path $projectRoot "assets\logo.png") (Join-Path $RuntimeDir "Resources\logo.png")

foreach ($name in @("ApexSenseBridgeUpdater.exe", "VIIPER-v0.7.0-asb.patch")) {
    $forbidden = Get-ChildItem -LiteralPath $RuntimeDir -Recurse -File -Filter $name
    if ($forbidden) {
        Fail "forbidden legacy file found in runtime: $name"
    }
}

Write-Host "Pulse runtime ready:"
Write-Host "  $RuntimeDir"
