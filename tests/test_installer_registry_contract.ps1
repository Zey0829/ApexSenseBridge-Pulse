$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$installerPath = Join-Path $projectRoot "installer\ApexSenseBridge.iss"
$manifestPath = Join-Path $projectRoot "installer\driver-manifest.json"
$controlPanelPath = Join-Path $projectRoot "src\control\ControlPanel.cpp"
$portableDriverPath = Join-Path $projectRoot "portable\Install-Drivers.ps1"
$installer = Get-Content -LiteralPath $installerPath -Raw
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$controlPanel = Get-Content -LiteralPath $controlPanelPath -Raw
$portableDriver = Get-Content -LiteralPath $portableDriverPath -Raw

function Assert-Contract([bool]$Condition, [string]$Message) {
    if (-not $Condition) {
        throw "Installer safety contract failed: $Message"
    }
}

$usbipVersion = [string]$manifest.'usbip-win2'.version
$usbipSha256 = [string]$manifest.'usbip-win2'.sha256
$hidHideVersion = [string]$manifest.HidHide.version
$hidHideSha256 = [string]$manifest.HidHide.sha256

# ApexSenseBridge Pulse never initiates USBip or HidHide removal, and never
# terminates a driver installer. The portable helper owns all driver work.
Assert-Contract (-not $installer.Contains('/REMOVEDEPENDENCIES')) `
    "installed app still accepts the unsafe legacy dependency-removal switch"
Assert-Contract (-not $controlPanel.Contains('/REMOVEDEPENDENCIES')) `
    "Control Panel still requests automatic dependency removal"
Assert-Contract (-not $installer.Contains('ShouldRemoveUsbip')) `
    "the installer still contains an automated USBip removal path"
Assert-Contract (-not $installer.Contains('GetUsbipUninstaller')) `
    "the installer still resolves the USBip uninstaller"
Assert-Contract (-not $installer.Contains('AuditUsbipRemoval')) `
    "the installer still contains USBip post-removal machinery"
Assert-Contract (-not [Regex]::IsMatch(
    $installer,
    '(?im)^Filename:.*(?:usbip|Usbip|HidHide|msiexec)'
)) "a [Run]/[UninstallRun] entry directly invokes or removes a kernel driver package"
Assert-Contract (-not $installer.Contains('taskkill')) `
    "the installer/uninstaller still force-terminates processes"

# Driver installation and verification are delegated to the pinned helper.
Assert-Contract ($installer -match 'Install-Drivers\.ps1') `
    "installer does not delegate driver setup to Install-Drivers.ps1"
Assert-Contract ([Regex]::IsMatch(
    $installer,
    '(?s)procedure\s+CurStepChanged.*?Install-Drivers\.ps1.*?ResultCode\s*<>\s*0.*?DriverInstallFailed\s*:=\s*True'
)) "driver helper failure is not surfaced or does not block post-install routing"
Assert-Contract ([Regex]::IsMatch(
    $installer,
    '(?s)function\s+NeedRestart\(\):\s*Boolean;.*?DriversWereReady'
)) "a fresh driver install does not require a Windows restart"
Assert-Contract ([Regex]::IsMatch(
    $installer,
    '(?s)function\s+DriversReady\(\):\s*Boolean;.*?usbip2_ude.*?usbip2_filter.*?HidHide'
)) "installer does not verify both pinned driver services before skipping setup"

# One-click routing, shortcuts and graceful shutdown must all be wired.
foreach ($required in @(
    'ApexSenseBridgePulse.exe',
    '--configure',
    '--install-task',
    '--background',
    '--shutdown',
    '--remove-task',
    '{commonstartup}\ApexSenseBridge Pulse',
    '{commondesktop}\ApexSenseBridge Pulse',
    'SOFTWARE\ApexSenseBridge',
    'LauncherExecutablePath')) {
    Assert-Contract ($installer.Contains($required)) `
        "installer is missing required one-click element: $required"
}
Assert-Contract ([Regex]::IsMatch(
    $installer,
    '(?m)^Name:\s*"\{commonstartup\}\\ApexSenseBridge Pulse";.*?Parameters:\s*"--background"'
)) "startup shortcut is not wired to the background launcher"
Assert-Contract (-not [Regex]::IsMatch(
    $installer,
    '(?im)^Type:\s*filesandordirs;\s*Name:.*(?:localappdata|ExtensionsData)'
)) "uninstaller deletes user settings or Playnite data without explicit consent"
Assert-Contract (-not $installer.Contains('ApexSenseBridgeUpdater.exe')) `
    "installer still ships the legacy updater that expects the old installer layout"

# The portable helper must enforce the same exact prerequisite versions and
# package hashes as the standard installer. Otherwise the two user-facing
# installation paths can silently diverge.
Assert-Contract ($portableDriver.Contains('$usbipVersion = "' + $usbipVersion + '"')) `
    "portable USBip version differs from driver-manifest.json"
Assert-Contract ($portableDriver.Contains('$usbipInstallerSha256 = "' + $usbipSha256 + '"')) `
    "portable USBip SHA-256 differs from driver-manifest.json"
Assert-Contract ($portableDriver.Contains('$hidHideVersion = "' + $hidHideVersion + '"')) `
    "portable HidHide version differs from driver-manifest.json"
Assert-Contract ($portableDriver.Contains('$hidHideInstallerSha256 = "' + $hidHideSha256 + '"')) `
    "portable HidHide SHA-256 differs from driver-manifest.json"
Assert-Contract ([Regex]::IsMatch(
    $portableDriver,
    '(?s)function\s+Resolve-PrerequisitePlan.*?' +
    '\$Snapshot\.HidHideVersion\s+-ne\s+\$hidHideVersion\s+-or\s+-not\s+\$Snapshot\.HidHideService'
)) "portable helper accepts a mismatched or incomplete HidHide registration"
Assert-Contract ([Regex]::IsMatch(
    $portableDriver,
    '(?s)function\s+Get-PrerequisiteSnapshot.*?' +
    'Get-ItemProperty\s+-LiteralPath\s+\$hidHideKey.*?' +
    'Test-Path\s+-LiteralPath\s+\$hidHideService'
)) "portable helper does not read the HidHide registration and driver service"
Assert-Contract ([Regex]::IsMatch(
    $portableDriver,
    '(?s)function\s+Assert-InstallerHash.*?' +
    'Get-FileHash\s+-LiteralPath\s+\$Path\s+-Algorithm\s+SHA256.*?-ne\s+\$ExpectedSha256'
)) "portable helper does not compare installer hashes against the pinned value"
Assert-Contract ($portableDriver.Contains('Assert-InstallerHash $hidHideInstaller $hidHideInstallerSha256')) `
    "portable helper does not verify the HidHide installer SHA-256"
Assert-Contract ($portableDriver.Contains('Assert-InstallerHash $usbipInstaller $usbipInstallerSha256')) `
    "portable helper does not verify the USBip installer SHA-256"
Assert-Contract ([Regex]::IsMatch(
    $portableDriver,
    '(?s)Invoke-BoundedInstaller\s+\$hidHideInstaller.*?' +
    'Resolve-PrerequisitePlan\s+\(Get-PrerequisiteSnapshot\).*?' +
    '\$after\.HidHideAction\s+-ne\s+"Ready"'
)) "portable helper does not verify HidHide registration and service after setup"
Write-Output "Installer safety contract passed."
