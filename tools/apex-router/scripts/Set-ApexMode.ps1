#requires -Version 7.0
# Core mode switch skeleton for Apex 5 router.
# Preflight + plan + minimal safe actions. No driver/service/registry changes.
# Community mode enables ASB Tray AudioAssist in tray_settings.json (backed up) before starting Tray.
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('Official', 'Community', 'Passthrough', 'Status', 'Stop')]
    [string]$Mode,
    [string]$GamePath = '',
    [switch]$DryRun,
    [string]$MockStatePath = '',
    [string]$TraySettingsPath = '',
    [switch]$Json,
    # Test-only fault injection for offline regression tests. It requires
    # -MockStatePath, and every action branch is simulated when set; real
    # processes, settings files and games are never touched.
    [ValidateSet('none', 'stop-ran-false', 'stop-timed-out', 'stop-exit-nonzero', 'tray-start-throws', 'game-launch-throws')]
    [string]$TestFault = 'none'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'ApexRouter.Common.ps1')

if ($TestFault -ne 'none' -and [string]::IsNullOrWhiteSpace($MockStatePath)) {
    Write-Output 'RESULT: REFUSED (test fault injection requires -MockStatePath; nothing was run)'
    exit 2
}

$routes = $null
$routeWarning = $null
try {
    $routes = Read-ApexRoutes -Root $Root
} catch {
    $routeWarning = $_.Exception.Message
}
if ($null -ne $routeWarning) { [Console]::Error.WriteLine("WARN: routes config unavailable: $routeWarning") }

$routesPaths = Get-ApexPaths -Root $Root -RoutesTable $routes

$state = $null
try {
    $state = Get-ApexPreflight -Root $Root -RoutesTable $routes -GamePath $GamePath -MockStatePath $MockStatePath
} catch {
    [Console]::Error.WriteLine("PREFLIGHT_FAILED: " + $_.Exception.Message)
    exit 3
}

$routeChoice = $null
if (-not [string]::IsNullOrWhiteSpace($GamePath)) {
    $routeChoice = Resolve-ApexRoute -RoutesTable $routes -Executable $GamePath
} else {
    $gameForRoute = Get-ApexProp $state 'game' $null
    $matched = Get-ApexProp $gameForRoute 'matched_route' $null
    if ($null -ne $matched) { $routeChoice = $matched }
}

if ($Mode -eq 'Status') {
    if ($Json) {
        $state | ConvertTo-Json -Depth 12
        exit 0
    }
    Format-ApexPreflightSummary -State $state | ForEach-Object { Write-Output $_ }
    if ($null -ne $routeChoice) { Write-Output (Format-ApexRouteLine $routeChoice) }
    exit 0
}

Write-Output ("MODE={0} DRY_RUN={1} MOCK={2}" -f $Mode, [bool]$DryRun, (-not [string]::IsNullOrWhiteSpace($MockStatePath)))
Format-ApexPreflightSummary -State $state | ForEach-Object { Write-Output $_ }
if ($null -ne $routeChoice) { Write-Output (Format-ApexRouteLine $routeChoice) }

$actions = [System.Collections.Generic.List[object]]::new()
$skips = [System.Collections.Generic.List[string]]::new()
$hints = [System.Collections.Generic.List[string]]::new()
$warnings = [System.Collections.Generic.List[string]]::new()
$blockers = [System.Collections.Generic.List[string]]::new()

$gameState = Get-ApexProp $state 'game' $null
$asbState = Get-ApexProp $state 'asb' $null
$officialState = Get-ApexProp $state 'official' $null
$svcState = Get-ApexProp $officialState 'service' $null
$hidState = Get-ApexProp $state 'hidhide' $null
$fxState = Get-ApexProp $state 'fx' $null
$vdState = Get-ApexProp $state 'virtual_devices' $null

$gameRunning = [bool](Get-ApexProp $gameState 'running' $false)
$fxProcs = @(Get-ApexProp $fxState 'processes' @())
$fxPortOn = [bool](Get-ApexProp $fxState 'port_3241_listening' $false)
$virtualApex6 = [bool](Get-ApexProp (Get-ApexProp $vdState 'apex6_37d7_2502' $null) 'present' $false)
$virtualDualSense = [bool](Get-ApexProp (Get-ApexProp $vdState 'dualsense_054c_0ce6' $null) 'present' $false)
$xhRunning = [bool](Get-ApexProp $fxState 'xhaptics_running' $false)
$svcFound = [bool](Get-ApexProp $svcState 'found' $false)
$svcRunState = [string](Get-ApexProp $svcState 'state' '')
$svcStartMode = [string](Get-ApexProp $svcState 'start_mode' '')

# Global game-running gate: switching is only allowed before game launch.
if ($gameRunning) {
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($gp in @(Get-ApexProp $gameState 'processes' @())) {
        $n = [string](Get-ApexProp $gp 'name' '')
        if (-not [string]::IsNullOrWhiteSpace($n)) { $names.Add($n) }
    }
    foreach ($gp in @(Get-ApexProp $gameState 'configured_matches' @())) {
        $n = [string](Get-ApexProp $gp 'name' '')
        if (-not [string]::IsNullOrWhiteSpace($n)) { $names.Add($n) }
    }
    $query = [string](Get-ApexProp $gameState 'query' '')
    $desc = 'unknown game process'
    if ($names.Count -gt 0) {
        $desc = (@($names | Select-Object -Unique) -join ', ')
    } elseif (-not [string]::IsNullOrWhiteSpace($query)) {
        $desc = $query
    }
    $msg = "Game process is running ($desc). Exit the game before switching; no hot-switch."
    if ($DryRun) {
        $warnings.Add($msg + ' DryRun continues to print the plan; a real run would refuse.')
    } else {
        $blockers.Add($msg)
    }
}

$gamePathResolved = ''
$gamePathExists = $false
if (-not [string]::IsNullOrWhiteSpace($GamePath)) {
    if (Test-Path -LiteralPath $GamePath -PathType Leaf) {
        $gamePathResolved = (Resolve-Path -LiteralPath $GamePath).Path
        $gamePathExists = $true
    }
}

if ($null -ne $routeChoice -and -not [string]::IsNullOrWhiteSpace($GamePath)) {
    $suggestMode = [string](Get-ApexProp $routeChoice 'mode' 'passthrough')
    if ($suggestMode -ine $Mode) {
        $warnings.Add("Route table suggests mode=$suggestMode for the supplied executable; requested $Mode is a manual override.")
    }
}

$conflictText = "fx chain or virtual Apex 6 device (37D7:2502) detected (fx_processes=$($fxProcs.Count), port_3241=$fxPortOn, virtual_2502=$virtualApex6)."
if ($Mode -eq 'Official' -or $Mode -eq 'Community') {
    if ($fxProcs.Count -gt 0 -or $fxPortOn -or $virtualApex6) {
        $blockers.Add($conflictText + ' Clean fx first; this script does not touch fx.')
    }
    if ($virtualDualSense) {
        $hints.Add('Virtual DualSense 054C:0CE6 is already present; verify no stale backend is active before using it.')
    }
    if ($xhRunning) {
        $hints.Add('xHaptics Engine process is running; left untouched.')
    }
}

if ($Mode -eq 'Stop' -or $Mode -eq 'Passthrough') {
    if ($fxProcs.Count -gt 0 -or $fxPortOn -or $virtualApex6) {
        $warnings.Add($conflictText + ' This script does not clean fx.')
    }
    if ($virtualDualSense) {
        $hints.Add('Virtual DualSense 054C:0CE6 is present; stop-active-sessions may detach it if it belongs to ASB.')
    }
    if ($xhRunning) {
        $hints.Add('xHaptics Engine process is running; left untouched.')
    }

    $stopDecision = Get-ApexStopActiveSessionsDecision -State $state -Paths $routesPaths
    if ($stopDecision.needed) {
        $actions.Add([pscustomobject]@{
            kind = 'asb-stop-active-sessions'
            label = ("Run ApexSenseBridge.exe stop-active-sessions: " + $stopDecision.engine_path)
            file = $stopDecision.engine_path
            working_dir = ''
            arguments = @('stop-active-sessions')
            timeout_ms = 15000
        })
    } elseif ($null -ne $stopDecision.blocker) {
        $blockers.Add($stopDecision.blocker)
    } else {
        $skips.Add($stopDecision.skip_reason)
    }

    if ([bool](Get-ApexProp $asbState 'any_related' $false) -and -not [bool](Get-ApexProp $asbState 'bridge_active' $false)) {
        $hints.Add('ApexSenseBridge-related processes exist but no active bridge (tray/engine/viiper); they are not killed by PID.')
    }
    if ($Mode -eq 'Passthrough') {
        if (-not [string]::IsNullOrWhiteSpace($GamePath)) {
            if (-not $gamePathExists) {
                $blockers.Add("GamePath not found or not a file: $GamePath")
            } elseif ($blockers.Count -eq 0 -and -not $gameRunning) {
                $launchDir = Split-Path -Parent $gamePathResolved
                $actions.Add([pscustomobject]@{
                    kind = 'game-launch'
                    label = ("Start game: " + $gamePathResolved)
                    file = $gamePathResolved
                    working_dir = $launchDir
                    arguments = @()
                    timeout_ms = 0
                })
                $hints.Add('Game is launched after ASB sessions are stopped.')
            } else {
                if ($gameRunning) {
                    $skips.Add('Game launch skipped because the game is already running or a blocker must be resolved first.')
                } else {
                    $skips.Add('Game launch skipped because a blocker must be resolved first.')
                }
            }
        } else {
            $hints.Add('No -GamePath given; only ASB sessions are stopped. Start the game after this script returns.')
        }
    }
    $hints.Add('No process is killed by PID and no service is stopped.')
    if ($Mode -eq 'Stop') {
        $hints.Add('After stopping sessions, use Restore-HidHide.ps1 to restore HidHide if needed.')
        $hints.Add('Tray/Control windows are not terminated; exit them manually if desired.')
    } else {
        $hints.Add('Passthrough creates no virtual controller.')
        $hints.Add('Restore-HidHide.ps1 can restore HidHide if needed.')
        $hints.Add('Tray (if any) is not terminated.')
    }
}

if ($Mode -eq 'Official') {
    if ([bool](Get-ApexProp $asbState 'bridge_active' $false)) {
        $blockers.Add('ASB is active (tray/engine/viiper). Run -Mode Stop first and exit ASB Tray before Official mode.')
    } elseif ([bool](Get-ApexProp $asbState 'any_related' $false)) {
        $hints.Add('ApexSenseBridge-related processes exist (control/updater/other); bridge is not active and no process is killed.')
    }
    if ([bool](Get-ApexProp $asbState 'control_running' $false)) {
        $hints.Add('ApexSenseBridgeControl window is open; close it manually if not needed.')
    }
    if (-not $svcFound) {
        $blockers.Add('Flydigi Space Station Service was not found; cannot confirm the official backend.')
    } elseif ($svcRunState -ine 'Running') {
        $blockers.Add("Flydigi Space Station Service is not Running (state=$svcRunState, start_mode=$svcStartMode). Starting it requires Administrator and is not done automatically; start it manually, then rerun.")
    } else {
        $hints.Add("Flydigi Space Station Service is Running (start_mode=$svcStartMode); service is not modified.")
    }
    if ([bool](Get-ApexProp $officialState 'ui_process_running' $false)) {
        $hints.Add('Space Station UI is running; leaving it open.')
    } else {
        $hints.Add('Space Station UI is not running; open it manually if you need official settings.')
    }
    if (-not [string]::IsNullOrWhiteSpace($GamePath)) {
        if (-not $gamePathExists) {
            $blockers.Add("GamePath not found or not a file: $GamePath")
        } else {
            $hints.Add('Official mode does not launch Space Station UI or the game automatically; open Space Station manually if needed, then start the game yourself.')
        }
    }
}

$traySettingsPathResolved = $TraySettingsPath
if ([string]::IsNullOrWhiteSpace($traySettingsPathResolved)) {
    $traySettingsPathResolved = Get-ApexDefaultTraySettingsPath
}

if ($Mode -eq 'Community') {
    if ([bool](Get-ApexProp $officialState 'ui_process_running' $false)) {
        $blockers.Add('Space Station UI is running. Close the Space Station window manually (not killed) before switching to Community, then rerun.')
    } else {
        $skips.Add('Space Station UI is not running.')
    }
    if ($svcFound) {
        $hints.Add("Keeping Flydigi Space Station Service as is (state=$svcRunState, start_mode=$svcStartMode).")
    } else {
        $hints.Add('Flydigi Space Station Service not found; Community mode does not change services.')
    }

    $traySettings = Get-ApexTraySettingsInfo -Path $traySettingsPathResolved
    $trayRunning = [bool](Get-ApexProp $asbState 'tray_running' $false)
    if ($trayRunning) {
        $skips.Add('ASB Tray is already running; not starting another instance.')
        if (-not $traySettings.valid) {
            $blockers.Add("ASB Tray is already running and its settings file cannot be read or parsed ($traySettingsPathResolved): $($traySettings.error) Audio assist cannot be confirmed. Exit ASB Tray manually from its tray menu and rerun; router does not end processes and does not edit settings.")
        } elseif (-not [bool]$traySettings.audio_assist) {
            $blockers.Add("ASB Tray is already running but audio assist is not enabled in $traySettingsPathResolved. Tray reads its settings only at startup. Exit ASB Tray manually from its tray menu and rerun; router does not end processes and does not edit settings.")
        } else {
            $warnings.Add("ASB Tray is already running and audio assist is enabled in $traySettingsPathResolved, but router cannot confirm that this running instance loaded the value at startup. If audio assist does not work, restart Tray manually; router does not edit settings while Tray runs.")
        }
    } elseif ([bool](Get-ApexProp $asbState 'bridge_active' $false)) {
        $blockers.Add('ASB engine/viiper is active without Tray; run -Mode Stop first.')
    } elseif (-not [bool](Get-ApexProp $routesPaths 'asb_tray_exists' $false)) {
        $candidatesText = (@(Get-ApexProp $routesPaths 'asb_candidates' @()) -join ', ')
        $blockers.Add("ASB Tray executable not found. Expected ApexSenseBridgeTray.exe in: $candidatesText")
    } else {
        $trayPath = [string](Get-ApexProp $routesPaths 'asb_tray_path' '')
        $trayDir = [string](Get-ApexProp $routesPaths 'asb_tray_dir' '')
        $traySettingsInvalid = $false
        $rumbleDryRunBlocked = $false
        if (-not $traySettings.valid) {
            $traySettingsInvalid = $true
            $blockers.Add("ASB Tray settings file cannot be used ($traySettingsPathResolved): $($traySettings.error) Fix or remove it manually; router will not rewrite JSON it cannot parse, because Tray would fall back to defaults.")
        } elseif ([bool]$traySettings.audio_assist) {
            $skips.Add("Audio assist is already enabled in ASB Tray settings ($traySettingsPathResolved); settings file is unchanged.")
        } elseif (-not [bool]$traySettings.effective_apex5_rumble) {
            $rumbleSource = [string](Get-ApexProp $traySettings 'effective_apex5_rumble_source' 'default')
            if ($rumbleSource -eq 'apex5') {
                $rumbleDetail = 'ControllerCalibrations.apex5.EnableRumble=false'
                $rumbleFix = 'set ControllerCalibrations.apex5.EnableRumble=true'
            } else {
                $rumbleDetail = 'top-level EnableRumble=false, migrated to Apex 5 because ControllerCalibrations.apex5 is absent or null'
                $rumbleFix = 'set top-level EnableRumble=true (or add an apex5 calibration with EnableRumble=true)'
            }
            $rumbleMsg = "Apex 5 grip rumble is disabled in $traySettingsPathResolved ($rumbleDetail). Grip audio haptics need rumble; trigger audio assist works without it. Enable grip rumble in ASB Tray (or $rumbleFix) and rerun; router does not change this preference."
            if ($DryRun) {
                # DryRun must not pretend the settings write would run: a real
                # run refuses before touching the file, so report it as blocked
                # and keep exit 0 for plan inspection.
                $blockers.Add($rumbleMsg)
                $rumbleDryRunBlocked = $true
            } else {
                $blockers.Add($rumbleMsg)
            }
        }

        if (-not $traySettingsInvalid -and -not $rumbleDryRunBlocked) {
            if (-not [bool]$traySettings.audio_assist) {
                $settingsSha = $traySettings.raw_sha256
                if ($traySettings.exists) {
                    $plannedBackup = New-ApexTraySettingsBackupPath -SettingsPath $traySettingsPathResolved -Sha256 ([string]$settingsSha)
                    $actions.Add([pscustomobject]@{
                        kind = 'asb-tray-settings-audio-assist'
                        label = ("Enable audio assist in ASB Tray settings, keeping other fields: " + $traySettingsPathResolved)
                        file = $traySettingsPathResolved
                        working_dir = ''
                        arguments = @()
                        timeout_ms = 0
                    })
                    $hints.Add(("Settings SHA-256 before change: " + (Format-ApexScalar $settingsSha) + "; planned backup: " + $plannedBackup))
                } else {
                    $actions.Add([pscustomobject]@{
                        kind = 'asb-tray-settings-audio-assist'
                        label = ("Create ASB Tray settings with full defaults and audio assist enabled: " + $traySettingsPathResolved)
                        file = $traySettingsPathResolved
                        working_dir = ''
                        arguments = @()
                        timeout_ms = 0
                    })
                    $hints.Add('ASB Tray settings file does not exist; a complete default settings object will be created (no backup needed).')
                }
            }

            $actions.Add([pscustomobject]@{
                kind = 'asb-tray-start'
                label = ("Start ASB Tray (auto-detects game and builds bridge): " + $trayPath)
                file = $trayPath
                working_dir = $trayDir
                arguments = @()
                timeout_ms = 0
            })
            $hints.Add('ASB Tray manages HidHide and its virtual DualSense bridge after start.')
            $hints.Add('Audio assist stays enabled in ASB Tray settings after this run; restore it with scripts\Restore-ApexTraySettings.ps1 -BackupPath <backup> if needed.')
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($GamePath)) {
        if (-not $gamePathExists) {
            $blockers.Add("GamePath not found or not a file: $GamePath")
        } elseif ($blockers.Count -eq 0 -and -not $gameRunning) {
            $launchDir = Split-Path -Parent $gamePathResolved
            $actions.Add([pscustomobject]@{
                kind = 'game-launch'
                label = ("Start game: " + $gamePathResolved)
                file = $gamePathResolved
                working_dir = $launchDir
                arguments = @()
                timeout_ms = 0
            })
        } else {
            if ($gameRunning) {
                $skips.Add('Game launch skipped because the game is already running or a blocker must be resolved first.')
            } else {
                $skips.Add('Game launch skipped because a blocker must be resolved first.')
            }
        }
    } else {
        $hints.Add('No -GamePath given; only ASB Tray is started. Start the game after this script returns.')
    }
}

Write-Output ("PLAN: mode={0} dry_run={1}" -f $Mode, [bool]$DryRun)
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
if (-not [string]::IsNullOrWhiteSpace($MockStatePath) -and $actions.Count -gt 0 -and $TestFault -eq 'none') {
    Write-Output 'RESULT: REFUSED (mock state cannot execute real actions; rerun with -DryRun)'
    exit 2
}
if ($actions.Count -eq 0) {
    Write-Output 'RESULT: OK (no actions needed)'
    exit 0
}

function Get-ApexTestStopResult {
    param([Parameter(Mandatory)][string]$Fault)
    $result = [pscustomobject]@{
        ran = $true
        timed_out = $false
        exit_code = 0
        stdout = ''
        stderr = ''
        error = $null
    }
    switch ($Fault) {
        'stop-ran-false' {
            $result.ran = $false
            $result.exit_code = $null
            $result.error = 'Simulated stop-active-sessions: process did not run.'
        }
        'stop-timed-out' {
            $result.timed_out = $true
            $result.exit_code = $null
            $result.error = 'Simulated stop-active-sessions: timed out.'
        }
        'stop-exit-nonzero' {
            $result.exit_code = 1
            $result.stderr = 'Simulated stop-active-sessions: non-zero exit.'
        }
        default { }
    }
    return $result
}

$failed = $false
$abortRemaining = $false
$abortReason = ''
$failedSteps = [System.Collections.Generic.List[string]]::new()
$gameStarted = $false
$gameLaunchPlanned = (@($actions | Where-Object { [string](Get-ApexProp $_ 'kind' '') -eq 'game-launch' }).Count -gt 0)
if ($TestFault -ne 'none') {
    Write-Output ("TEST_FAULT: fault={0} (actions are simulated; no real process, file, or game is touched)" -f $TestFault)
}
foreach ($a in $actions) {
    if ($abortRemaining) {
        Write-Output ("SKIP: not executed after the {0} step failed: {1}" -f $abortReason, $a.label)
        continue
    }
    switch ([string]$a.kind) {
        'asb-tray-settings-audio-assist' {
            if ($TestFault -ne 'none') {
                Write-Output ("TEST_FAULT: simulated settings step ok path={0}" -f [string]$a.file)
            } else {
                # Mock tests decide everything from the fixture; a real run re-checks
                # the live process right before writing to narrow the race window.
                if ([string]::IsNullOrWhiteSpace($MockStatePath)) {
                    $liveTray = Test-ApexTrayProcessRunning
                    if ($null -eq $liveTray) {
                        $failed = $true
                        $abortRemaining = $true
                        $abortReason = 'ASB Tray settings'
                        $failedSteps.Add('ASB Tray settings')
                        Write-Output 'ERROR: process list could not be read; ASB Tray settings were not changed. Rerun when the process list is readable.'
                        continue
                    }
                    if ([bool]$liveTray) {
                        $failed = $true
                        $abortRemaining = $true
                        $abortReason = 'ASB Tray settings'
                        $failedSteps.Add('ASB Tray settings')
                        Write-Output 'ERROR: ASB Tray started meanwhile; settings were not changed. Exit ASB Tray manually and rerun.'
                        continue
                    }
                }
                $settingsResult = Set-ApexTrayAudioAssist -Path ([string]$a.file)
                if ($settingsResult.ok) {
                    Write-Output ("SETTINGS: status={0} path={1}" -f $settingsResult.status, $settingsResult.path)
                    Write-Output ("SETTINGS: SHA256_BEFORE={0}" -f (Format-ApexScalar $settingsResult.sha_before))
                    Write-Output ("SETTINGS: BACKUP={0}" -f (Format-ApexScalar $settingsResult.backup_path))
                    Write-Output ("SETTINGS: BACKUP_SHA256={0}" -f (Format-ApexScalar $settingsResult.backup_sha256))
                    Write-Output ("SETTINGS: SHA256_AFTER={0}" -f (Format-ApexScalar $settingsResult.sha_after))
                    if (-not [string]::IsNullOrWhiteSpace([string]$settingsResult.backup_path)) {
                        Write-Output ("RESTORE: To undo, run scripts\Restore-ApexTraySettings.ps1 -BackupPath ""{0}""" -f $settingsResult.backup_path)
                    }
                } else {
                    $failed = $true
                    $abortRemaining = $true
                    $abortReason = 'ASB Tray settings'
                    $failedSteps.Add('ASB Tray settings')
                    Write-Output ("ERROR: ASB Tray settings were not changed: " + [string]$settingsResult.error)
                }
            }
        }
        'asb-stop-active-sessions' {
            $r = $null
            if ($TestFault -ne 'none') {
                $r = Get-ApexTestStopResult -Fault $TestFault
            } else {
                $r = Invoke-ApexExternalProcess -FilePath ([string]$a.file) -Arguments @($a.arguments) -TimeoutMs ([int]$a.timeout_ms)
            }
            $exitText = Format-ApexScalar $r.exit_code
            Write-Output ("EXEC: stop-active-sessions ran={0} exit={1} timed_out={2}" -f $r.ran, $exitText, $r.timed_out)
            $outText = ([string]$r.stdout).Trim()
            if (-not [string]::IsNullOrWhiteSpace($outText)) { Write-Output ("OUT: " + $outText) }
            $errText = ([string]$r.stderr).Trim()
            if (-not [string]::IsNullOrWhiteSpace($errText)) { Write-Output ("ERR: " + $errText) }
            if (-not [string]::IsNullOrWhiteSpace([string]$r.error)) { Write-Output ("ERR: " + [string]$r.error) }
            if (-not $r.ran -or $r.timed_out -or $r.exit_code -ne 0) {
                $failed = $true
                $abortRemaining = $true
                $abortReason = 'stop-active-sessions'
                $failedSteps.Add('stop-active-sessions')
                Write-Output ("ERROR: stop-active-sessions failed (ran={0} exit={1} timed_out={2})" -f $r.ran, $exitText, $r.timed_out)
            }
        }
        'asb-tray-start' {
            try {
                if ($TestFault -ne 'none') {
                    if ($TestFault -eq 'tray-start-throws') {
                        throw 'Simulated ASB Tray start failure (test fault injection).'
                    }
                    Write-Output 'EXEC: started ASB Tray pid=0 (simulated test fault)'
                } else {
                    $startArgs = @{ FilePath = [string]$a.file; PassThru = $true }
                    if (-not [string]::IsNullOrWhiteSpace([string]$a.working_dir)) { $startArgs['WorkingDirectory'] = [string]$a.working_dir }
                    $proc = Start-Process @startArgs
                    Write-Output ("EXEC: started ASB Tray pid={0}" -f $proc.Id)
                    Start-Sleep -Seconds 2
                }
            } catch {
                $failed = $true
                $abortRemaining = $true
                $abortReason = 'ASB Tray start'
                $failedSteps.Add('ASB Tray start')
                Write-Output ("ERROR: failed to start ASB Tray: " + $_.Exception.Message)
            }
        }
        'game-launch' {
            try {
                if ($TestFault -ne 'none') {
                    if ($TestFault -eq 'game-launch-throws') {
                        throw 'Simulated game launch failure (test fault injection).'
                    }
                    $gameStarted = $true
                    Write-Output 'EXEC: started game pid=0 (simulated test fault)'
                } else {
                    $startArgs = @{ FilePath = [string]$a.file; PassThru = $true }
                    if (-not [string]::IsNullOrWhiteSpace([string]$a.working_dir)) { $startArgs['WorkingDirectory'] = [string]$a.working_dir }
                    $proc = Start-Process @startArgs
                    $gameStarted = $true
                    Write-Output ("EXEC: started game pid={0}" -f $proc.Id)
                }
            } catch {
                $failed = $true
                $abortRemaining = $true
                $abortReason = 'game launch'
                $failedSteps.Add('game launch')
                Write-Output ("ERROR: failed to start game: " + $_.Exception.Message)
            }
        }
        default {
            $failed = $true
            $abortRemaining = $true
            $abortReason = 'unknown action'
            $failedSteps.Add(("unknown action '" + [string]$a.kind + "'"))
            Write-Output ("ERROR: unknown action kind: " + [string]$a.kind)
        }
    }
}

if ($failed) {
    $stepsText = if ($failedSteps.Count -gt 0) { (@($failedSteps.ToArray()) -join ', ') } else { 'unknown' }
    $gameOutcome = if ($gameStarted) {
        'game was started'
    } elseif ($gameLaunchPlanned) {
        'game was not started'
    } else {
        'no game launch was planned'
    }
    Write-Output ("RESULT: ERROR (failed step(s): {0}; {1})" -f $stepsText, $gameOutcome)
    exit 3
}
Write-Output 'RESULT: OK'
exit 0
