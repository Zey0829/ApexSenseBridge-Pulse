#requires -Version 7.0
# Baseline restore skeleton: Stop-ApexLayers + Restore-HidHide + service status.
# Does not uninstall drivers, stop services, or delete backups.
[CmdletBinding()]
param(
    [switch]$DryRun,
    [string]$MockStatePath = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'ApexRouter.Common.ps1')

Write-Output ("MODE=Restore-Baseline DRY_RUN={0} MOCK={1}" -f [bool]$DryRun, (-not [string]::IsNullOrWhiteSpace($MockStatePath)))

$routes = $null
try {
    $routes = Read-ApexRoutes -Root $Root
} catch {
    [Console]::Error.WriteLine("WARN: routes config unavailable: " + $_.Exception.Message)
}

try {
    $state = Get-ApexPreflight -Root $Root -RoutesTable $routes -MockStatePath $MockStatePath
} catch {
    Write-Output ("RESULT: ERROR preflight failed: " + $_.Exception.Message)
    exit 3
}

$gameState = Get-ApexProp $state 'game' $null
$gameRunning = [bool](Get-ApexProp $gameState 'running' $false)
if ($gameRunning -and -not $DryRun) {
    Write-Output 'GAME: running=True; refusing Restore-Baseline while a game is running.'
    Write-Output 'RESULT: REFUSED'
    exit 2
}
if ($gameRunning -and $DryRun) {
    Write-Output 'WARN: game process is running; a real Restore-Baseline would refuse.'
}

$pwsh = 'C:\Program Files\PowerShell\7\pwsh.exe'
if (-not (Test-Path -LiteralPath $pwsh -PathType Leaf)) {
    $pwsh = Join-Path $PSHOME 'pwsh.exe'
}

$childArgs = [System.Collections.Generic.List[string]]::new()
if ($DryRun) { $childArgs.Add('-DryRun') }
if (-not [string]::IsNullOrWhiteSpace($MockStatePath)) {
    $childArgs.Add('-MockStatePath')
    $childArgs.Add($MockStatePath)
}

Write-Output 'STEP 1: Stop-ApexLayers'
& $pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Stop-ApexLayers.ps1') @childArgs
$stopCode = $LASTEXITCODE
Write-Output ("STEP 1 EXIT: " + $stopCode)

Write-Output 'STEP 2: Restore-HidHide'
& $pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Restore-HidHide.ps1') @childArgs
$hidCode = $LASTEXITCODE
Write-Output ("STEP 2 EXIT: " + $hidCode)

Write-Output 'STEP 3: Service status'
try {
    $stateNow = Get-ApexPreflight -Root $Root -RoutesTable $routes -MockStatePath $MockStatePath
    Write-Output (Get-ApexServiceStatusLine $stateNow)
} catch {
    Write-Output ("SERVICE: error=" + $_.Exception.Message)
}

$code = 0
if ($stopCode -ne 0) { $code = $stopCode } elseif ($hidCode -ne 0) { $code = $hidCode }
if ($code -eq 0) {
    Write-Output 'RESULT: OK'
} else {
    Write-Output ("RESULT: FAILED exit=" + $code)
}
exit $code
