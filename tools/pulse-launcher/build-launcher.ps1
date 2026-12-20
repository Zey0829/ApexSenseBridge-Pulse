param(
    [string]$OutputPath = "",
    [string]$CscPath = ""
)

$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent (Split-Path -Parent $here)
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path $repoRoot "build-win\Release\ApexSenseBridgePulse.exe"
}
if ([string]::IsNullOrWhiteSpace($CscPath)) {
    $candidates = @(
        "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe",
        "C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\Roslyn\csc.exe",
        "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $CscPath = $candidate
            break
        }
    }
}
if ([string]::IsNullOrWhiteSpace($CscPath) -or -not (Test-Path -LiteralPath $CscPath -PathType Leaf)) {
    throw "csc.exe not found. Pass -CscPath."
}
$outDir = Split-Path -Parent $OutputPath
if (-not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}
$source = Join-Path $here "ApexSenseBridgePulse.cs"
$manifest = Join-Path $here "app.manifest"
$icon = Join-Path $repoRoot "assets\app.ico"
$argsList = @(
    "/nologo",
    "/target:winexe",
    "/platform:anycpu",
    "/optimize+",
    "/codepage:65001",
    "/out:$OutputPath",
    "/win32manifest:$manifest",
    "/r:System.dll",
    "/r:System.Core.dll",
    "/r:System.Windows.Forms.dll",
    "/r:System.Drawing.dll",
    "/r:System.Web.Extensions.dll",
    $source
)
if (Test-Path -LiteralPath $icon -PathType Leaf) {
    $argsList = @("/win32icon:$icon") + $argsList
}
& $CscPath @argsList
if ($LASTEXITCODE -ne 0) {
    throw "Launcher compilation failed with exit code $LASTEXITCODE"
}
Get-Item -LiteralPath $OutputPath | Select-Object FullName, Length
