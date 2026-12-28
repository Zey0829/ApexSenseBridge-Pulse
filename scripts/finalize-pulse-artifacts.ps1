param(
    [switch]$KeepRouterZip
)

$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$distDir = Join-Path $projectRoot "dist"

$cmakeText = Get-Content -LiteralPath (Join-Path $projectRoot "CMakeLists.txt") -Raw
if ($cmakeText -notmatch 'project\(ApexSenseBridge\s+VERSION\s+([0-9]+\.[0-9]+\.[0-9]+)') {
    throw "Could not read the project version from CMakeLists.txt"
}
$version = $Matches[1]
$releaseLabel = "$version-pulse"

$setupName = "ApexSenseBridge-Pulse-Setup-$releaseLabel.exe"
$portableName = "ApexSenseBridge-Pulse-$releaseLabel-Portable.zip"
$routerName = "Apex5-Router.zip"

$setup = Join-Path $distDir $setupName
$portable = Join-Path $distDir $portableName
$router = Join-Path $distDir $routerName
foreach ($path in @($setup, $portable)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Finalize error: missing release asset $path"
    }
}

$routerSource = Join-Path $projectRoot "tools\apex-router"
if (-not $KeepRouterZip -or -not (Test-Path -LiteralPath $router -PathType Leaf)) {
    if (-not (Test-Path -LiteralPath (Join-Path $routerSource "config\routes.json") -PathType Leaf)) {
        throw "Finalize error: router sources are missing at $routerSource"
    }
    if (Test-Path -LiteralPath $router) {
        Remove-Item -LiteralPath $router -Force
    }
    Compress-Archive -Path (Join-Path $routerSource "*") -DestinationPath $router -CompressionLevel Optimal
}

$lines = foreach ($name in @($setupName, $portableName, $routerName)) {
    $path = Join-Path $distDir $name
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    "$hash  $name"
}
$checksumPath = Join-Path $distDir "SHA256SUMS.txt"
[System.IO.File]::WriteAllLines($checksumPath, [string[]]$lines, [System.Text.UTF8Encoding]::new($false))

Write-Host "Pulse release assets finalized:"
Get-Content -LiteralPath $checksumPath | ForEach-Object { Write-Host "  $_" }
