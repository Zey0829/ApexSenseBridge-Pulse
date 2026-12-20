#requires -Version 7.0
# Stop active ASB bridge sessions only. Does not kill processes by PID and does not stop services.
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
    Write-Output ("MODE=Stop-ApexLayers DRY_RUN={0}" -f [bool]$DryRun)
    Write-Output ("RESULT: ERROR preflight failed: " + $_.Exception.Message)
    exit 3
}

Write-Output ("MODE=Stop-ApexLayers DRY_RUN={0} MOCK={1}" -f [bool]$DryRun, (-not [string]::IsNullOrWhiteSpace($MockStatePath)))
Format-ApexPreflightSummary -State $state | ForEach-Object { Write-Output $_ }

$actions = [System.Collections.Generic.List[object]]::new()
$skips = [System.Collections.Generic.List[string]]::new()
$hints = [System.Collections.Generic.List[string]]::new()
$warnings = [System.Collections.Generic.List[string]]::new()
$blockers = [System.Collections.Generic.List[string]]::new()

$gameState = Get-ApexProp $state 'game' $null
$gameRunning = [bool](Get-ApexProp $gameState 'running' $false)
if ($gameRunning) {
    if ($DryRun) {
        $warnings.Add('Game process is running. DryRun continues; a real run would refuse.')
    } else {
        $blockers.Add('Game process is running. Exit the game before stopping the ASB layer; no hot-switch.')
    }
}

$decision = Get-ApexStopActiveSessionsDecision -State $state -Paths $routesPaths
if ($decision.needed) {
    $actions.Add([pscustomobject]@{
        label = ("Run ApexSenseBridge.exe stop-active-sessions: " + $decision.engine_path)
        file = $decision.engine_path
        arguments = @('stop-active-sessions')
        timeout_ms = 15000
    })
} elseif ($null -ne $decision.blocker) {
    $blockers.Add($decision.blocker)
} else {
    $skips.Add($decision.skip_reason)
}
$hints.Add('No process is killed by PID and no service is stopped.')
$hints.Add('After stopping, use Restore-HidHide.ps1 to restore HidHide if needed.')

Write-Output 'PLAN:'
foreach ($a in $actions) {
    $tag = if ($DryRun) { 'WOULD_RUN' } else { 'RUN' }
    Write-Output ("  [{0}] {1}" -f $tag, $a.label)
}
foreach ($s in $skips) { Write-Output ("  [SKIP] " + $s) }
foreach ($h in $hints) { Write-Output ("  [HINT] " + $h) }
foreach ($w in $warnings) { Write-Output ("  [WARN] " + $w) }
foreach ($b in $blockers) { Write-Output ("  [BLOCKED] " + $b) }

if ($DryRun) {
    if ($blockers.Count -gt 0) {
        Write-Output ("RESULT: DRY_RUN (real run would refuse: " + $blockers.Count + " blocker(s))")
    } else {
        Write-Output 'RESULT: DRY_RUN'
    }
    exit 0
}
if ($blockers.Count -gt 0) {
    Write-Output ("RESULT: REFUSED (" + $blockers.Count + " blocker(s); no changes made)")
    exit 2
}
if (-not [string]::IsNullOrWhiteSpace($MockStatePath) -and $actions.Count -gt 0) {
    Write-Output 'RESULT: REFUSED (mock state cannot execute real actions; rerun with -DryRun)'
    exit 2
}
if ($actions.Count -eq 0) {
    Write-Output 'RESULT: OK (no actions needed)'
    exit 0
}

$failed = $false
foreach ($a in $actions) {
    $r = Invoke-ApexExternalProcess -FilePath ([string]$a.file) -Arguments @($a.arguments) -TimeoutMs ([int]$a.timeout_ms)
    $exitText = Format-ApexScalar $r.exit_code
    Write-Output ("EXEC: stop-active-sessions ran={0} exit={1} timed_out={2}" -f $r.ran, $exitText, $r.timed_out)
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
Write-Output 'RESULT: OK'
exit 0
