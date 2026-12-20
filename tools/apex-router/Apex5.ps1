#requires -Version 7.0
# Apex 5 router user entry point (plain text).
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('status', 'official', 'community', 'passthrough', 'stop', 'restore', 'play', 'menu')]
    [string]$Action,
    [string]$GamePath = '',
    [switch]$DryRun,
    [string]$MockStatePath = '',
    [string]$TraySettingsPath = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot

$pwsh = 'C:\Program Files\PowerShell\7\pwsh.exe'
if (-not (Test-Path -LiteralPath $pwsh -PathType Leaf)) {
    $pwsh = Join-Path $PSHOME 'pwsh.exe'
}

. (Join-Path $Root 'scripts\ApexRouter.Common.ps1')

$script:ActionExitCode = 0

function Get-PlayRoute {
    param([Parameter(Mandatory)][string]$GamePathValue)
    $routesTable = $null
    try {
        $routesTable = Read-ApexRoutes -Root $Root
    } catch {
        [Console]::Error.WriteLine("WARN: routes config unavailable: " + $_.Exception.Message)
    }
    $route = Resolve-ApexRoute -RoutesTable $routesTable -Executable $GamePathValue
    $routeMode = ([string](Get-ApexProp $route 'mode' 'passthrough')).ToLowerInvariant()
    if ($routeMode -notin @('official', 'community', 'passthrough')) { $routeMode = 'passthrough' }
    return [pscustomobject]@{ route = $route; mode = $routeMode }
}

function Invoke-PlayAction {
    param([AllowEmptyString()][string]$GamePathValue = '')
    $gp = $GamePathValue
    if ([string]::IsNullOrWhiteSpace($gp)) {
        Write-Output 'PLAY: -GamePath is required for -Action play; nothing was started.'
        $script:ActionExitCode = 2
        return
    }
    $gp = $gp.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($gp) -or -not (Test-Path -LiteralPath $gp -PathType Leaf)) {
        Write-Output ("PLAY: GamePath not found or not a file: " + $gp + "; nothing was started.")
        $script:ActionExitCode = 2
        return
    }
    $resolved = (Resolve-Path -LiteralPath $gp).Path

    $playRoute = Get-PlayRoute -GamePathValue $resolved
    $routeIdText = [string](Get-ApexProp (Get-ApexProp $playRoute 'route' $null) 'route_id' '')
    if ([string]::IsNullOrWhiteSpace($routeIdText)) { $routeIdText = '-' }
    $sourceText = [string](Get-ApexProp (Get-ApexProp $playRoute 'route' $null) 'source' '-')
    Write-Output ("PLAY: game={0} route_id={1} mode={2} source={3}" -f (Get-ApexExeName $resolved), $routeIdText, [string]$playRoute.mode, $sourceText)

    $modeName = switch ([string]$playRoute.mode) {
        'official' { 'Official' }
        'community' { 'Community' }
        default { 'Passthrough' }
    }
    $argList = [System.Collections.Generic.List[string]]::new()
    $argList.Add('-Mode')
    $argList.Add($modeName)
    $argList.Add('-GamePath')
    $argList.Add($resolved)
    if ($DryRun) { $argList.Add('-DryRun') }
    if (-not [string]::IsNullOrWhiteSpace($MockStatePath)) {
        $argList.Add('-MockStatePath')
        $argList.Add($MockStatePath)
    }
    if (-not [string]::IsNullOrWhiteSpace($TraySettingsPath)) {
        $argList.Add('-TraySettingsPath')
        $argList.Add($TraySettingsPath)
    }
    $arr = $argList.ToArray()
    & $pwsh -NoProfile -File (Join-Path $Root 'scripts\Set-ApexMode.ps1') @arr
    $script:ActionExitCode = [int]$LASTEXITCODE
    return
}

function Invoke-ApexAction {
    param(
        [Parameter(Mandatory)][string]$Selected,
        [string]$GamePathValue = ''
    )
    $sel = $Selected.ToLowerInvariant()
    if ($sel -eq 'play') {
        Invoke-PlayAction -GamePathValue $GamePathValue
        return
    }
    $argList = [System.Collections.Generic.List[string]]::new()
    if ($sel -eq 'restore') {
        if ($DryRun) { $argList.Add('-DryRun') }
        if (-not [string]::IsNullOrWhiteSpace($MockStatePath)) {
            $argList.Add('-MockStatePath')
            $argList.Add($MockStatePath)
        }
        $arr = $argList.ToArray()
        & $pwsh -NoProfile -File (Join-Path $Root 'scripts\Restore-Baseline.ps1') @arr
        $script:ActionExitCode = [int]$LASTEXITCODE
        return
    }
    $modeMap = @{
        'status' = 'Status'
        'official' = 'Official'
        'community' = 'Community'
        'passthrough' = 'Passthrough'
        'stop' = 'Stop'
    }
    if (-not $modeMap.ContainsKey($sel)) {
        Write-Output ("Unknown action: " + $Selected)
        $script:ActionExitCode = 2
        return
    }
    $argList.Add('-Mode')
    $argList.Add($modeMap[$sel])
    if (-not [string]::IsNullOrWhiteSpace($GamePathValue)) {
        $argList.Add('-GamePath')
        $argList.Add($GamePathValue)
    }
    if ($DryRun) { $argList.Add('-DryRun') }
    if (-not [string]::IsNullOrWhiteSpace($MockStatePath)) {
        $argList.Add('-MockStatePath')
        $argList.Add($MockStatePath)
    }
    if (-not [string]::IsNullOrWhiteSpace($TraySettingsPath)) {
        $argList.Add('-TraySettingsPath')
        $argList.Add($TraySettingsPath)
    }
    $arr = $argList.ToArray()
    & $pwsh -NoProfile -File (Join-Path $Root 'scripts\Set-ApexMode.ps1') @arr
    $script:ActionExitCode = [int]$LASTEXITCODE
    return
}

if ([string]::IsNullOrWhiteSpace($Action)) { $Action = 'menu' }

if ($Action -eq 'menu') {
    $choiceMap = @{
        '1' = 'status'
        '2' = 'official'
        '3' = 'community'
        '4' = 'passthrough'
        '5' = 'stop'
        '6' = 'restore'
        '7' = 'play'
    }
    while ($true) {
        Write-Output 'Apex 5 Router'
        Write-Output '  1) status   2) official   3) community   4) passthrough   5) stop   6) restore   7) play   0) exit'
        $choice = Read-Host 'Select'
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice.Trim() -eq '0' -or $choice.Trim() -eq 'q') { break }
        $key = $choice.Trim()
        if (-not $choiceMap.ContainsKey($key)) {
            Write-Output 'Invalid choice.'
            continue
        }
        $sel = $choiceMap[$key]
        $gp = $GamePath
        if ([string]::IsNullOrWhiteSpace($gp) -and $sel -in @('official', 'community', 'passthrough', 'play')) {
            $prompt = 'Game exe path (optional, Enter to skip)'
            if ($sel -eq 'play') { $prompt = 'Game exe path (required for play)' }
            $entered = Read-Host $prompt
            if (-not [string]::IsNullOrWhiteSpace($entered)) { $gp = $entered.Trim().Trim('"') }
        }
        Invoke-ApexAction -Selected $sel -GamePathValue $gp
        Write-Output ("EXIT_CODE=" + $script:ActionExitCode)
    }
    exit 0
}

Invoke-ApexAction -Selected $Action -GamePathValue $GamePath
exit $script:ActionExitCode
