#requires -Version 7.0
# Read-only preflight for Apex Router first-version skeleton.
# Outputs a single JSON object. No services, processes, registry, or devices are changed.
[CmdletBinding()]
param(
    [string]$GamePath = '',
    [string]$MockStatePath = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'ApexRouter.Common.ps1')

$routes = $null
$routeWarning = $null
try {
    $routes = Read-ApexRoutes -Root $Root
} catch {
    $routeWarning = $_.Exception.Message
}

try {
    $state = Get-ApexPreflight -Root $Root -RoutesTable $routes -GamePath $GamePath -MockStatePath $MockStatePath
    if ($null -ne $routeWarning) {
        $existing = @(Get-ApexProp $state 'warnings' @())
        $merged = @($existing) + @("Routes config unavailable: $routeWarning")
        if ($state.PSObject.Properties['warnings']) {
            $state.warnings = $merged
        } else {
            $state | Add-Member -NotePropertyName warnings -NotePropertyValue $merged -Force
        }
    }
    $state | ConvertTo-Json -Depth 12
    exit 0
} catch {
    $errorState = [pscustomobject]@{
        schema_version = 1
        generated_at = (Get-Date).ToString('o')
        mode = 'live'
        error = $_.Exception.Message
    }
    $errorState | ConvertTo-Json -Depth 4
    exit 3
}
