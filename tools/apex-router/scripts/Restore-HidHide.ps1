#requires -Version 7.0
# Restore HidHide to the safe default for the Apex 5 router skeleton.
# First version: unhide hidden Apex 5 entries, cloak-off, inv-off. Does not touch app entries.
[CmdletBinding()]
param(
    [switch]$DryRun,
    [string]$MockStatePath = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'ApexRouter.Common.ps1')

$routes = $null
try {
    $routes = Read-ApexRoutes -Root $Root
} catch {
    [Console]::Error.WriteLine("WARN: routes config unavailable: " + $_.Exception.Message)
}
$routesPaths = Get-ApexPaths -Root $Root -RoutesTable $routes

try {
    $state = Get-ApexPreflight -Root $Root -RoutesTable $routes -MockStatePath $MockStatePath
} catch {
    Write-Output ("MODE=Restore-HidHide DRY_RUN={0}" -f [bool]$DryRun)
    Write-Output ("RESULT: ERROR preflight failed: " + $_.Exception.Message)
    exit 3
}

Write-Output ("MODE=Restore-HidHide DRY_RUN={0} MOCK={1}" -f [bool]$DryRun, (-not [string]::IsNullOrWhiteSpace($MockStatePath)))
Format-ApexPreflightSummary -State $state | Where-Object { $_ -match '^(ADMIN:|HIDHIDE:)' } | ForEach-Object { Write-Output $_ }

$hidState = Get-ApexProp $state 'hidhide' $null
$adminState = Get-ApexProp $state 'admin' $null
$isAdmin = [bool](Get-ApexProp $adminState 'is_admin' $false)
$available = [bool](Get-ApexProp $hidState 'available' $false)

if (-not $available) {
    Write-Output 'RESULT: REFUSED (HidHideCLI is unavailable; cannot read or restore HidHide state)'
    exit 2
}

$cliPath = [string](Get-ApexProp $hidState 'cli_path' '')
if ([string]::IsNullOrWhiteSpace($cliPath)) {
    $cliPath = [string](Get-ApexProp $routesPaths 'hidhide_cli' '')
}

$hidden = @(Get-ApexProp $hidState 'hidden_devices' @())
$apexHidden = @($hidden | Where-Object { [string]$_ -match 'VID_37D7&PID_2501' })
$otherHidden = @($hidden | Where-Object { [string]$_ -notmatch 'VID_37D7&PID_2501' })
$apps = @(Get-ApexProp $hidState 'apps' @())
$cloakOn = Get-ApexProp $hidState 'cloak_on' $null
$inverseOn = Get-ApexProp $hidState 'inverse_on' $null

$actions = [System.Collections.Generic.List[object]]::new()
$skips = [System.Collections.Generic.List[string]]::new()
$hints = [System.Collections.Generic.List[string]]::new()
$warnings = [System.Collections.Generic.List[string]]::new()

foreach ($entry in $apexHidden) {
    $entryText = [string]$entry
    $actions.Add([pscustomobject]@{
        label = ('HidHideCLI.exe --dev-unhide "' + $entryText + '"')
        arguments = @('--dev-unhide', $entryText)
    })
}
if ($cloakOn -eq $true) {
    $actions.Add([pscustomobject]@{ label = 'HidHideCLI.exe --cloak-off'; arguments = @('--cloak-off') })
}
if ($inverseOn -eq $true) {
    $actions.Add([pscustomobject]@{ label = 'HidHideCLI.exe --inv-off'; arguments = @('--inv-off') })
}

if ($actions.Count -eq 0) {
    $safeDefault = ($cloakOn -eq $false) -and ($inverseOn -eq $false) -and ($apexHidden.Count -eq 0)
    if ($safeDefault) {
        $skips.Add('HidHide already at safe default (cloak-off, no hidden Apex 5 entries, inverse off).')
    } else {
        $skips.Add('No actionable HidHide changes detected.')
    }
    if ($null -eq $cloakOn) {
        $warnings.Add('HidHide cloak state is unknown; no cloak action planned.')
    }
}
if ($otherHidden.Count -gt 0) {
    $hints.Add("Other hidden devices left unchanged ($($otherHidden.Count)); this script does not remove other device entries.")
}
if ($apps.Count -gt 0) {
    $hints.Add("App allowlist left unchanged ($($apps.Count) entries); no other tool entries are removed.")
}
if ($actions.Count -gt 0) {
    $hints.Add('Real HidHide changes require an elevated PowerShell 7 session (Administrator).')
}

Write-Output 'PLAN:'
foreach ($a in $actions) {
    $tag = if ($DryRun) { 'WOULD_RUN' } else { 'RUN' }
    Write-Output ("  [{0}] {1}" -f $tag, $a.label)
}
foreach ($s in $skips) { Write-Output ("  [SKIP] " + $s) }
foreach ($h in $hints) { Write-Output ("  [HINT] " + $h) }
foreach ($w in $warnings) { Write-Output ("  [WARN] " + $w) }

if ($DryRun) {
    Write-Output 'RESULT: DRY_RUN'
    exit 0
}
if ($actions.Count -eq 0) {
    Write-Output 'RESULT: OK (no actions needed)'
    exit 0
}
if (-not $isAdmin) {
    Write-Output 'RESULT: REFUSED (HidHide changes require Administrator; no changes made)'
    exit 4
}
if (-not [string]::IsNullOrWhiteSpace($MockStatePath)) {
    Write-Output 'RESULT: REFUSED (mock state cannot execute real actions; rerun with -DryRun)'
    exit 2
}
if ([string]::IsNullOrWhiteSpace($cliPath) -or -not (Test-Path -LiteralPath $cliPath -PathType Leaf)) {
    Write-Output ("RESULT: REFUSED (HidHideCLI not found: $cliPath)")
    exit 2
}

$failed = $false
foreach ($a in $actions) {
    $r = Invoke-ApexExternalProcess -FilePath $cliPath -Arguments @($a.arguments) -TimeoutMs 8000
    Write-Output ("EXEC: {0} ran={1} exit={2} timed_out={3}" -f $a.label, $r.ran, (Format-ApexScalar $r.exit_code), $r.timed_out)
    $outText = ([string]$r.stdout).Trim()
    if (-not [string]::IsNullOrWhiteSpace($outText)) { Write-Output ("OUT: " + $outText) }
    $errText = ([string]$r.stderr).Trim()
    if (-not [string]::IsNullOrWhiteSpace($errText)) { Write-Output ("ERR: " + $errText) }
    if (-not [string]::IsNullOrWhiteSpace([string]$r.error)) { Write-Output ("ERR: " + [string]$r.error) }
    if (-not $r.ran -or $r.timed_out -or $r.exit_code -ne 0) { $failed = $true }
}
if ($failed) {
    Write-Output 'RESULT: ERROR'
    exit 3
}

try {
    $afterState = Get-ApexPreflight -Root $Root -RoutesTable $routes
    $hidAfter = Get-ApexProp $afterState 'hidhide' $null
    $cloakAfter = Get-ApexProp $hidAfter 'cloak_on' $null
    $hiddenAfter = @(Get-ApexProp $hidAfter 'hidden_devices' @())
    $apexAfter = @(Get-ApexProp $hidAfter 'hidden_apex5_entries' @())
    if ($apexAfter.Count -eq 0 -and $hiddenAfter.Count -gt 0) {
        $apexAfter = @($hiddenAfter | Where-Object { [string]$_ -match 'VID_37D7&PID_2501' })
    }
    Write-Output ("VERIFY: cloak_on={0} apex5_hidden={1} inverse_on={2}" -f (Format-ApexScalar $cloakAfter), $apexAfter.Count, (Format-ApexScalar (Get-ApexProp $hidAfter 'inverse_on' $null)))
    if ($cloakAfter -eq $true -or $apexAfter.Count -gt 0) {
        Write-Output 'RESULT: ERROR (HidHide state not fully restored)'
        exit 3
    }
} catch {
    Write-Output ("WARN: post-restore verification failed: " + $_.Exception.Message)
}
Write-Output 'RESULT: OK'
exit 0
