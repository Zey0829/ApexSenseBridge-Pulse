param(
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$distDir = Join-Path $projectRoot "dist"
$stagingDir = Join-Path $distDir "ApexSenseBridge-Pulse-Portable"

function Fail([string]$Message) {
    throw "ApexSenseBridge portable package: $Message"
}

$cmakeText = Get-Content -LiteralPath (Join-Path $projectRoot "CMakeLists.txt") -Raw
if ($cmakeText -notmatch 'project\(ApexSenseBridge\s+VERSION\s+([0-9]+\.[0-9]+\.[0-9]+)') {
    Fail "could not read the project version from CMakeLists.txt"
}
$releaseLabel = "$($Matches[1])-pulse"
$runtimeDir = Join-Path $distDir "runtime-$releaseLabel"
$zipPath = Join-Path $distDir "ApexSenseBridge-Pulse-$releaseLabel-Portable.zip"

if (-not $SkipBuild) {
    Write-Host "Building native portable payload..."
    & (Join-Path $PSScriptRoot "build-windows.ps1")
    if ($LASTEXITCODE -ne 0) { Fail "native build failed" }

    Write-Host "Building portable Tray application..."
    & (Join-Path $PSScriptRoot "build-tray-app.ps1")
    if ($LASTEXITCODE -ne 0) { Fail "Tray app build failed" }

    Write-Host "Building portable Pulse launcher..."
    & (Join-Path $PSScriptRoot "..\tools\pulse-launcher\build-launcher.ps1")
    if ($LASTEXITCODE -ne 0) { Fail "Pulse launcher build failed" }
}

& (Join-Path $PSScriptRoot "build-pulse-runtime.ps1") -RuntimeDir $runtimeDir
if (-not (Test-Path -LiteralPath (Join-Path $runtimeDir "ApexSenseBridge.exe") -PathType Leaf)) {
    Fail "runtime assembly failed"
}

New-Item -ItemType Directory -Path $distDir -Force | Out-Null
$distFull = [System.IO.Path]::GetFullPath($distDir).TrimEnd('\')
$stagingFull = [System.IO.Path]::GetFullPath($stagingDir).TrimEnd('\')
if (-not $stagingFull.StartsWith($distFull + '\', [StringComparison]::OrdinalIgnoreCase)) {
    Fail "refusing to replace unexpected staging path: $stagingFull"
}
if (Test-Path -LiteralPath $stagingFull) {
    Remove-Item -LiteralPath $stagingFull -Recurse -Force
}
New-Item -ItemType Directory -Path $stagingFull -Force | Out-Null
Copy-Item -Path (Join-Path $runtimeDir "*") -Destination $stagingFull -Recurse -Force

try {
    if (Test-Path -LiteralPath $zipPath) {
        Remove-Item -LiteralPath $zipPath -Force
    }
    Compress-Archive -Path (Join-Path $stagingFull "*") -DestinationPath $zipPath -CompressionLevel Optimal

    if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
        Fail "ZIP creation succeeded without producing $zipPath"
    }
} finally {
    if (Test-Path -LiteralPath $stagingFull) {
        Remove-Item -LiteralPath $stagingFull -Recurse -Force
    }
}

Write-Host ""
Write-Host "Portable package ready:" -ForegroundColor Green
Write-Host "  $zipPath"
Write-Host "  SHA-256 $((Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash)"
