#requires -Version 7.0
# Restore ASB Tray settings (tray_settings.json) from a router-created backup.
# Refuses while ASB Tray is running; DryRun only prints the plan.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BackupPath,
    [string]$SettingsPath = '',
    [switch]$DryRun,
    [string]$MockStatePath = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'ApexRouter.Common.ps1')

if ([string]::IsNullOrWhiteSpace($SettingsPath)) {
    $SettingsPath = Get-ApexDefaultTraySettingsPath
}
Write-Output ("RESTORE_TRAY_SETTINGS: dry_run={0} backup={1} settings={2}" -f [bool]$DryRun, $BackupPath, $SettingsPath)

if ([string]::IsNullOrWhiteSpace($BackupPath) -or -not (Test-Path -LiteralPath $BackupPath -PathType Leaf)) {
    Write-Output ("RESULT: REFUSED (backup not found: " + $BackupPath + ")")
    exit 2
}
if ([string]::IsNullOrWhiteSpace($SettingsPath)) {
    Write-Output 'RESULT: REFUSED (settings path is empty)'
    exit 2
}

$trayRunning = $false
if ([string]::IsNullOrWhiteSpace($MockStatePath)) {
    $liveCheck = Test-ApexTrayProcessRunning
    if ($null -eq $liveCheck) {
        Write-Output 'RESULT: REFUSED (process list could not be read; cannot prove ASB Tray is stopped)'
        exit 2
    }
    $trayRunning = [bool]$liveCheck
} else {
    $state = $null
    try {
        $state = Get-ApexPreflight -Root $Root -MockStatePath $MockStatePath
    } catch {
        Write-Output ("RESULT: REFUSED (preflight failed: " + $_.Exception.Message + ")")
        exit 2
    }
    $asb = Get-ApexProp $state 'asb' $null
    $trayRunning = [bool](Get-ApexProp $asb 'tray_running' $false)
}
if ($trayRunning) {
    Write-Output 'RESULT: REFUSED (ASB Tray is running; exit it manually from the tray menu, then rerun)'
    exit 2
}

$backupBytes = $null
try {
    $backupBytes = [System.IO.File]::ReadAllBytes($BackupPath)
} catch {
    Write-Output ("RESULT: REFUSED (backup cannot be read: " + $_.Exception.Message + ")")
    exit 2
}
$backupHash = Get-ApexBytesSha256 -Bytes $backupBytes
Write-Output ("BACKUP_SHA256: " + $backupHash)
$sidecarPath = $BackupPath + '.sha256'
if (Test-Path -LiteralPath $sidecarPath -PathType Leaf) {
    $expected = $null
    try {
        $sidecarText = Read-ApexJsonText -Path $sidecarPath
        $expected = ($sidecarText.Trim() -split '\s+')[0].ToLowerInvariant()
    } catch {
        $expected = $null
    }
    if ([string]::IsNullOrWhiteSpace($expected)) {
        Write-Output 'RESULT: REFUSED (backup .sha256 sidecar is unreadable)'
        exit 2
    }
    if ($expected -ne $backupHash) {
        Write-Output 'RESULT: REFUSED (backup bytes do not match the .sha256 sidecar; wrong or modified backup)'
        exit 2
    }
    Write-Output 'SIDECAR: hash matches'
} else {
    Write-Output 'WARN: backup .sha256 sidecar not found; only the backup bytes themselves were checked'
}

$backupText = [System.Text.Encoding]::UTF8.GetString($backupBytes)
if ($backupText.Length -gt 0 -and $backupText[0] -eq [char]0xFEFF) { $backupText = $backupText.Substring(1) }
$backupNode = $null
try {
    $backupNode = [System.Text.Json.Nodes.JsonNode]::Parse($backupText)
} catch {
    $backupNode = $null
}
if ($backupNode -isnot [System.Text.Json.Nodes.JsonObject]) {
    Write-Output 'RESULT: REFUSED (backup does not contain a JSON object; not restoring)'
    exit 2
}

$currentHash = 'none'
if (Test-Path -LiteralPath $SettingsPath -PathType Leaf) {
    try {
        $currentHash = Get-ApexBytesSha256 -Bytes ([System.IO.File]::ReadAllBytes($SettingsPath))
    } catch {
        Write-Output ("RESULT: REFUSED (current settings cannot be read: " + $_.Exception.Message + ")")
        exit 2
    }
}
Write-Output ("SHA256_BEFORE: " + $currentHash)

$dir = [System.IO.Path]::GetDirectoryName($SettingsPath)
if ([string]::IsNullOrWhiteSpace($dir)) { $dir = '.' }
if ($DryRun) {
    Write-Output ("WOULD_RESTORE: copy backup bytes back to " + $SettingsPath + " (pre-restore copy would be kept: " + (Join-Path $dir 'tray_settings.json.before-restore') + ")")
    Write-Output 'RESULT: DRY_RUN'
    exit 0
}

try {
    if (-not (Test-Path -LiteralPath $dir)) { [System.IO.Directory]::CreateDirectory($dir) | Out-Null }
    if (Test-Path -LiteralPath $SettingsPath -PathType Leaf) {
        $preRestore = Join-Path $dir ('tray_settings.json.before-restore.' + (Get-Date).ToString('yyyyMMdd-HHmmssfff'))
        Copy-Item -LiteralPath $SettingsPath -Destination $preRestore -Force
        Write-Output ("PRE_RESTORE_COPY: " + $preRestore)
    }
    $tmpPath = $SettingsPath + '.restore-tmp.' + [System.Guid]::NewGuid().ToString('N')
    [System.IO.File]::WriteAllBytes($tmpPath, $backupBytes)
    if (Test-Path -LiteralPath $SettingsPath -PathType Leaf) {
        [System.IO.File]::Replace($tmpPath, $SettingsPath, [NullString]::Value)
    } else {
        [System.IO.File]::Move($tmpPath, $SettingsPath, $false)
    }
    $finalHash = Get-ApexBytesSha256 -Bytes ([System.IO.File]::ReadAllBytes($SettingsPath))
    if ($finalHash -ne $backupHash) {
        Write-Output ("RESULT: ERROR (restored file hash " + $finalHash + " does not match backup " + $backupHash + ")")
        exit 3
    }
    Write-Output ("SHA256_AFTER: " + $finalHash)
} catch {
    Write-Output ("RESULT: ERROR (restore failed: " + $_.Exception.Message + ")")
    exit 3
}
Write-Output 'RESULT: OK (ASB Tray settings restored from backup)'
exit 0
