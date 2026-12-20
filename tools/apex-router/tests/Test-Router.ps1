#requires -Version 7.0
# Offline/read-only test suite for Apex Router first-version skeleton.
# Uses mock fixtures and DryRun for system-facing paths; settings write tests
# call the helper only on temporary files under a GUID temp directory. One live
# preflight is read-only, and the real user tray_settings.json is never used.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $Root 'scripts\ApexRouter.Common.ps1')

$pwsh = 'C:\Program Files\PowerShell\7\pwsh.exe'
if (-not (Test-Path -LiteralPath $pwsh -PathType Leaf)) {
    $pwsh = Join-Path $PSHOME 'pwsh.exe'
}

$script:Pass = 0
$script:Fail = 0
$script:Failures = [System.Collections.Generic.List[string]]::new()

function Assert-True {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][bool]$Condition,
        [string]$Detail = ''
    )
    if ($Detail.Length -gt 600) { $Detail = $Detail.Substring(0, 600) + '...' }
    if ($Condition) {
        $script:Pass++
        Write-Output ("PASS: " + $Name)
    } else {
        $script:Fail++
        $msg = if ([string]::IsNullOrWhiteSpace($Detail)) { $Name } else { $Name + ' :: ' + $Detail }
        $script:Failures.Add($msg)
        Write-Output ("FAIL: " + $msg)
    }
}

function Invoke-RouterScript {
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [string[]]$Arguments = @()
    )
    $raw = & $pwsh -NoProfile -File $ScriptPath @Arguments 2>&1
    $code = $LASTEXITCODE
    $text = ($raw | Out-String)
    return [pscustomobject]@{ ExitCode = [int]$code; Output = $text }
}

function ConvertFrom-JsonSafe {
    param([string]$Text)
    try {
        return ($Text | ConvertFrom-Json -ErrorAction Stop)
    } catch {
        return $null
    }
}

$fixturesDir = Join-Path $PSScriptRoot 'fixtures'
$idle = Join-Path $fixturesDir 'preflight-idle.json'
$gameRunning = Join-Path $fixturesDir 'preflight-game-running.json'
$cloakOn = Join-Path $fixturesDir 'preflight-cloak-on.json'
$asbActive = Join-Path $fixturesDir 'preflight-asb-active.json'
$degraded = Join-Path $fixturesDir 'preflight-degraded.json'
$uiRunning = Join-Path $fixturesDir 'preflight-ui-running.json'

$testPreflight = Join-Path $Root 'scripts\Test-Preflight.ps1'
$setMode = Join-Path $Root 'scripts\Set-ApexMode.ps1'
$stopLayers = Join-Path $Root 'scripts\Stop-ApexLayers.ps1'
$restoreHid = Join-Path $Root 'scripts\Restore-HidHide.ps1'
$restoreBaseline = Join-Path $Root 'scripts\Restore-Baseline.ps1'
$restoreTraySettings = Join-Path $Root 'scripts\Restore-ApexTraySettings.ps1'
$apex5 = Join-Path $Root 'Apex5.ps1'

# Every write test uses this temp directory. The real user settings file is
# never read by these tests because -TraySettingsPath is always supplied.
$script:TempDir = Join-Path ([System.IO.Path]::GetTempPath()) ('apex-router-test-' + [System.Guid]::NewGuid().ToString('N'))
[void][System.IO.Directory]::CreateDirectory($script:TempDir)

function New-TestTraySettings {
    param(
        [Parameter(Mandatory)][string]$Name,
        [AllowEmptyString()][string]$SourceFixture = '',
        [AllowEmptyString()][string]$Content = ''
    )
    $path = Join-Path $script:TempDir $Name
    if (-not [string]::IsNullOrWhiteSpace($SourceFixture)) {
        Copy-Item -LiteralPath $SourceFixture -Destination $path -Force
    } elseif ($Content.Length -gt 0) {
        [System.IO.File]::WriteAllText($path, $Content, [System.Text.UTF8Encoding]::new($false))
    } else {
        throw 'New-TestTraySettings needs a fixture or content.'
    }
    return $path
}

function Get-TestSha256 {
    param([Parameter(Mandatory)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-TestDirNames {
    param([Parameter(Mandatory)][string]$Path)
    return @(Get-ChildItem -LiteralPath $Path -File | ForEach-Object { $_.Name })
}

$legacyFixture = Join-Path $fixturesDir 'tray-settings-legacy.json'
$rumbleOffFixture = Join-Path $fixturesDir 'tray-settings-rumble-off.json'

Write-Output '--- syntax and ASCII ---'
$ps1Files = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Filter '*.ps1')
$badSyntax = [System.Collections.Generic.List[string]]::new()
$badAscii = [System.Collections.Generic.List[string]]::new()
foreach ($f in $ps1Files) {
    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$parseErrors)
    if ($null -ne $parseErrors -and $parseErrors.Count -gt 0) {
        $first = $parseErrors[0]
        $badSyntax.Add("$($f.Name): $($first.Message)")
    }
    $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
    $nonAscii = @($bytes | Where-Object { $_ -gt 127 })
    if ($nonAscii.Count -gt 0) { $badAscii.Add($f.Name) }
}
$dataFiles = @((Join-Path $Root 'config\routes.json'))
foreach ($f in @(Get-ChildItem -LiteralPath $fixturesDir -File -Filter '*.json')) { $dataFiles += $f.FullName }
foreach ($f in $dataFiles) {
    $bytes = [System.IO.File]::ReadAllBytes($f)
    $nonAscii = @($bytes | Where-Object { $_ -gt 127 })
    if ($nonAscii.Count -gt 0) { $badAscii.Add((Split-Path -Leaf $f)) }
}
Assert-True 'syntax: all PowerShell files parse' ($badSyntax.Count -eq 0) ($badSyntax -join '; ')
Assert-True 'ascii: scripts and config/fixtures are ASCII only' ($badAscii.Count -eq 0) ($badAscii -join ', ')
Assert-True 'syntax: expected script files present' ($ps1Files.Count -ge 8) ("count=" + $ps1Files.Count)
$readmeText = ''
try { $readmeText = [System.IO.File]::ReadAllText((Join-Path $Root 'README.md'), [System.Text.Encoding]::UTF8) } catch { $readmeText = '' }
Assert-True 'docs: README covers audio assist, backup, restore and tray-running rules' (($readmeText -match 'AudioAssist') -and ($readmeText -match 'Restore-ApexTraySettings\.ps1') -and ($readmeText -match 'tray_settings\.json\.bak\.') -and ($readmeText -match '-BackupPath')) ''

Write-Output '--- routes config ---'
$table = $null
$routeLoadOk = $false
$routeLoadDetail = ''
try {
    $table = Read-ApexRoutes -Root $Root
    $routeLoadOk = $true
} catch {
    $routeLoadDetail = $_.Exception.Message
}
Assert-True 'routes: config loads and validates' $routeLoadOk $routeLoadDetail
if ($routeLoadOk) {
    $routeErrors = @(Test-ApexRouteTable $table)
    Assert-True 'routes: validator returns zero errors' ($routeErrors.Count -eq 0) ($routeErrors -join '; ')
    $routes = @(Get-ApexProp $table 'routes' @())
    $modes = @($routes | ForEach-Object { [string](Get-ApexProp $_ 'mode' '') } | Select-Object -Unique)
    Assert-True 'routes: covers official/community/passthrough' (('official' -in $modes) -and ('community' -in $modes) -and ('passthrough' -in $modes)) ($modes -join ',')
    $officialRoutes = @($routes | Where-Object { [string](Get-ApexProp $_ 'mode' '') -eq 'official' })
    $submodes = @($officialRoutes | ForEach-Object { [string](Get-ApexProp $_ 'official_submode' '') } | Select-Object -Unique)
    Assert-True 'routes: official covers mod example' ('mod' -in $submodes) ($submodes -join ',')
    $dsStdTable = [pscustomobject]@{
        schema_version = 1
        routes = @(
            [pscustomobject]@{ id = 'sample-ds'; mode = 'official'; official_submode = 'ds'; executables = @('sample-ds.exe'); notes = 'sample ds rule' },
            [pscustomobject]@{ id = 'sample-standard'; mode = 'official'; official_submode = 'standard'; executables = @('sample-standard.exe'); notes = 'sample standard rule' }
        )
    }
    $dsStdErrors = @(Test-ApexRouteTable $dsStdTable)
    Assert-True 'routes: validator still accepts official ds/standard' ($dsStdErrors.Count -eq 0) ($dsStdErrors -join '; ')
    $notesOk = $true
    foreach ($r in $routes) {
        $note = Get-ApexProp $r 'notes' ''
        if ([string]::IsNullOrWhiteSpace([string]$note)) { $notesOk = $false }
    }
    Assert-True 'routes: every rule has notes and executables' ($notesOk -and (@($routes | Where-Object { @(Get-ApexProp $_ 'executables' @()).Count -eq 0 }).Count -eq 0))

    $rOfficial = Resolve-ApexRoute -RoutesTable $table -Executable 'ForzaHorizon6.exe'
    Assert-True 'routes: resolves official mod example' ($rOfficial.matched -and $rOfficial.mode -eq 'official' -and $rOfficial.official_submode -eq 'mod' -and $rOfficial.route_id -eq 'forza-horizon-6-official-mod') (Format-ApexRouteLine $rOfficial)
    $rCommunity = Resolve-ApexRoute -RoutesTable $table -Executable 'C:\Games\sb-win64-shipping.exe'
    Assert-True 'routes: resolves community example by leaf name' ($rCommunity.matched -and $rCommunity.mode -eq 'community') (Format-ApexRouteLine $rCommunity)
    $rPass = Resolve-ApexRoute -RoutesTable $table -Executable 'r5apex_dx12.exe'
    Assert-True 'routes: resolves passthrough example' ($rPass.matched -and $rPass.mode -eq 'passthrough') (Format-ApexRouteLine $rPass)
    $rUnknown = Resolve-ApexRoute -RoutesTable $table -Executable 'unknown-game.exe'
    Assert-True 'routes: unmatched executable defaults to passthrough' ((-not $rUnknown.matched) -and $rUnknown.mode -eq 'passthrough' -and $rUnknown.source -eq 'defaults') (Format-ApexRouteLine $rUnknown)

    $badTable = [pscustomobject]@{
        schema_version = 1
        routes = @(
            [pscustomobject]@{
                id = 'bad-rule'
                mode = 'community'
                official_submode = 'ds'
                executables = @('a.exe')
                notes = ''
            }
        )
    }
    $badErrors = @(Test-ApexRouteTable $badTable)
    Assert-True 'routes: validator rejects invalid rule' ($badErrors.Count -ge 2) ($badErrors -join '; ')
}

Write-Output '--- preflight ---'
$r = Invoke-RouterScript -ScriptPath $testPreflight -Arguments @('-MockStatePath', $idle)
Assert-True 'preflight mock idle exits 0' ($r.ExitCode -eq 0) $r.Output
$p = ConvertFrom-JsonSafe $r.Output
$sections = @('admin', 'asb', 'virtual_devices', 'physical_apex5', 'official', 'hidhide', 'fx', 'game')
$sectionsOk = ($null -ne $p)
if ($sectionsOk) {
    foreach ($s in $sections) {
        if ($null -eq (Get-ApexProp $p $s $null)) { $sectionsOk = $false }
    }
}
Assert-True 'preflight mock idle has all required sections' $sectionsOk 'missing section'
if ($null -ne $p) {
    Assert-True 'preflight mock idle reports game not running and hidhide off' ((-not [bool](Get-ApexProp (Get-ApexProp $p 'game') 'running' $true)) -and ([bool](Get-ApexProp (Get-ApexProp $p 'hidhide') 'cloak_on' $true) -eq $false))
    $dev = Get-ApexProp (Get-ApexProp $p 'virtual_devices') 'dualsense_054c_0ce6' $null
    $phys = Get-ApexProp $p 'physical_apex5' $null
    Assert-True 'preflight mock idle has virtual/physical device fields' (($null -ne $dev) -and ($null -ne (Get-ApexProp $phys 'visible' $null)))
}

$rDeg = Invoke-RouterScript -ScriptPath $testPreflight -Arguments @('-MockStatePath', $degraded)
$pDeg = ConvertFrom-JsonSafe $rDeg.Output
Assert-True 'preflight mock degraded exits 0 with JSON' (($rDeg.ExitCode -eq 0) -and ($null -ne $pDeg)) $rDeg.Output
if ($null -ne $pDeg) {
    Assert-True 'preflight mock degraded tolerates unavailable CLI/service' ((-not [bool](Get-ApexProp (Get-ApexProp $pDeg 'hidhide') 'available' $true)) -and (-not [bool](Get-ApexProp (Get-ApexProp (Get-ApexProp $pDeg 'official') 'service') 'found' $true)))
}

$rLive = Invoke-RouterScript -ScriptPath $testPreflight -Arguments @()
$pLive = ConvertFrom-JsonSafe $rLive.Output
$liveOk = ($rLive.ExitCode -eq 0) -and ($null -ne $pLive) -and ($null -ne (Get-ApexProp $pLive 'hidhide')) -and ($null -ne (Get-ApexProp $pLive 'physical_apex5')) -and ($null -ne (Get-ApexProp $pLive 'official'))
Assert-True 'preflight live read-only returns valid JSON' $liveOk ("exit=" + $rLive.ExitCode + " " + $rLive.Output)

$rLiveGame = Invoke-RouterScript -ScriptPath $testPreflight -Arguments @('-GamePath', 'pwsh.exe')
$pLiveGame = ConvertFrom-JsonSafe $rLiveGame.Output
$lg = if ($null -ne $pLiveGame) { Get-ApexProp $pLiveGame 'game' $null } else { $null }
$liveGameOk = ($rLiveGame.ExitCode -eq 0) -and ($null -ne $lg) -and ([bool](Get-ApexProp $lg 'running' $false)) -and ([bool](Get-ApexProp $lg 'explicit_running' $false)) -and ([string](Get-ApexProp $lg 'query' '') -eq 'pwsh.exe')
Assert-True 'preflight live GamePath query detects running pwsh process' $liveGameOk ("exit=" + $rLiveGame.ExitCode + " " + $rLiveGame.Output)

Write-Output '--- status ---'
$rStatusJson = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Status', '-MockStatePath', $idle, '-Json')
$sJson = ConvertFrom-JsonSafe $rStatusJson.Output
Assert-True 'status -Json returns parseable JSON' (($rStatusJson.ExitCode -eq 0) -and ($null -ne $sJson) -and ([bool](Get-ApexProp (Get-ApexProp $sJson 'admin') 'is_admin' $true) -eq $false)) $rStatusJson.Output
$rStatusText = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Status', '-MockStatePath', $idle)
Assert-True 'status plain text prints sections' (($rStatusText.ExitCode -eq 0) -and ($rStatusText.Output -match 'ADMIN:') -and ($rStatusText.Output -match 'ASB:') -and ($rStatusText.Output -match 'HIDHIDE:') -and ($rStatusText.Output -match 'GAME:')) $rStatusText.Output
$rStatusDeg = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Status', '-MockStatePath', $degraded)
Assert-True 'status degraded prints service and hidhide error lines' (($rStatusDeg.ExitCode -eq 0) -and ($rStatusDeg.Output -match 'SPACE_STATION_SERVICE:') -and ($rStatusDeg.Output -match 'HIDHIDE_ERROR:')) $rStatusDeg.Output

Write-Output '--- dry-run plans ---'
$rOff = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Official', '-DryRun', '-MockStatePath', $idle)
Assert-True 'dry-run official exits 0 and prints preflight/plan' (($rOff.ExitCode -eq 0) -and ($rOff.Output -match 'DRY_RUN=True') -and ($rOff.Output -match 'PLAN: mode=Official') -and ($rOff.Output -match 'SPACE_STATION_SERVICE:')) $rOff.Output
$rOffAsb = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Official', '-DryRun', '-MockStatePath', $asbActive)
Assert-True 'dry-run official blocks when ASB active' (($rOffAsb.ExitCode -eq 0) -and ($rOffAsb.Output -match 'ASB is active') -and ($rOffAsb.Output -match '\[BLOCKED\]')) $rOffAsb.Output

$comSettingsDry = New-TestTraySettings -Name 'com-dry.json' -SourceFixture $legacyFixture
$comDryHash = Get-TestSha256 $comSettingsDry
$rCom = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-DryRun', '-MockStatePath', $idle, '-TraySettingsPath', $comSettingsDry)
Assert-True 'dry-run community plans ASB Tray start' (($rCom.ExitCode -eq 0) -and ($rCom.Output -match 'DRY_RUN=True') -and ($rCom.Output -match '\[WOULD_RUN\]') -and ($rCom.Output -match 'ApexSenseBridgeTray\.exe')) $rCom.Output
Assert-True 'dry-run community plans audio assist settings before Tray start' (($rCom.Output -match 'Enable audio assist') -and ($rCom.Output.IndexOf('Enable audio assist') -lt $rCom.Output.IndexOf('Start ASB Tray'))) $rCom.Output
Assert-True 'dry-run community prints planned backup and SHA-256' (($rCom.Output -match 'Settings SHA-256 before change:') -and ($rCom.Output -match 'planned backup:') -and ($rCom.Output -match '\.bak\.')) $rCom.Output
Assert-True 'dry-run community does not write settings or backups' (((Get-TestSha256 $comSettingsDry) -eq $comDryHash) -and (@(Get-TestDirNames $script:TempDir | Where-Object { $_ -match '\.bak\.' -or $_ -match '\.sha256$' -or $_ -match '\.tmp\.' }).Count -eq 0)) ((Get-TestDirNames $script:TempDir) -join ',')

$rStopAsb = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Stop', '-DryRun', '-MockStatePath', $asbActive)
Assert-True 'dry-run stop plans stop-active-sessions and HidHide hint' (($rStopAsb.ExitCode -eq 0) -and ($rStopAsb.Output -match 'stop-active-sessions') -and ($rStopAsb.Output -match 'WOULD_RUN') -and ($rStopAsb.Output -match 'Restore-HidHide\.ps1')) $rStopAsb.Output
$rStopIdle = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Stop', '-DryRun', '-MockStatePath', $idle)
Assert-True 'dry-run stop skips when no ASB bridge is active' (($rStopIdle.ExitCode -eq 0) -and ($rStopIdle.Output -match '\[SKIP\]') -and ($rStopIdle.Output -match 'No active ASB bridge')) $rStopIdle.Output

$rPassAsb = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Passthrough', '-DryRun', '-MockStatePath', $asbActive)
Assert-True 'dry-run passthrough stops ASB sessions and creates no virtual controller' (($rPassAsb.ExitCode -eq 0) -and ($rPassAsb.Output -match 'stop-active-sessions') -and ($rPassAsb.Output -match 'Passthrough creates no virtual controller')) $rPassAsb.Output

Write-Output '--- running-game refusal and mock guard ---'
$runningGameSettings = New-TestTraySettings -Name 'game-run.json' -SourceFixture $legacyFixture
foreach ($m in @('Official', 'Community', 'Passthrough', 'Stop')) {
    $rr = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', $m, '-MockStatePath', $gameRunning, '-TraySettingsPath', $runningGameSettings)
    Assert-True ("reject: $m with running game exits 2") (($rr.ExitCode -eq 2) -and ($rr.Output -match 'RESULT: REFUSED') -and ($rr.Output -match 'Game process is running')) ("exit=" + $rr.ExitCode + " " + $rr.Output)
    Assert-True ("reject: $m running-game path executes nothing") (-not ($rr.Output -match 'EXEC:') -and -not ($rr.Output -match 'started ASB Tray') -and -not ($rr.Output -match 'started game')) $rr.Output
}
$dryGameSettings = New-TestTraySettings -Name 'dry-game.json' -SourceFixture $legacyFixture
$rDryGame = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-DryRun', '-MockStatePath', $gameRunning, '-TraySettingsPath', $dryGameSettings)
Assert-True 'dry-run allowed with running game and warns' (($rDryGame.ExitCode -eq 0) -and ($rDryGame.Output -match 'DRY_RUN=True') -and ($rDryGame.Output -match 'real run would refuse') -and ($rDryGame.Output -match 'RESULT: DRY_RUN')) $rDryGame.Output

$guardSettings = New-TestTraySettings -Name 'guard.json' -SourceFixture $legacyFixture
$guardHash = Get-TestSha256 $guardSettings
$rGuard = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-MockStatePath', $idle, '-TraySettingsPath', $guardSettings)
Assert-True 'mock guard: non-dry-run with real actions refuses' (($rGuard.ExitCode -eq 2) -and ($rGuard.Output -match 'mock state cannot execute real actions')) $rGuard.Output
Assert-True 'mock guard: no tray or game started' (-not ($rGuard.Output -match 'EXEC:') -and -not ($rGuard.Output -match 'started ASB Tray')) $rGuard.Output
$guardBackups = @(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'guard.json.bak.*')
Assert-True 'mock guard: settings file untouched and no backup' (((Get-TestSha256 $guardSettings) -eq $guardHash) -and ($guardBackups.Count -eq 0)) $rGuard.Output

$rStopMockIdle = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Stop', '-MockStatePath', $idle)
Assert-True 'stop with idle mock and no dry-run is a safe no-op' (($rStopMockIdle.ExitCode -eq 0) -and ($rStopMockIdle.Output -match 'RESULT: OK \(no actions needed\)') -and -not ($rStopMockIdle.Output -match 'EXEC:')) $rStopMockIdle.Output

Write-Output '--- Restore-HidHide ---'
$rHidDry = Invoke-RouterScript -ScriptPath $restoreHid -Arguments @('-DryRun', '-MockStatePath', $cloakOn)
Assert-True 'restore-hidhide dry-run plans dev-unhide and cloak-off' (($rHidDry.ExitCode -eq 0) -and ($rHidDry.Output -match '--dev-unhide') -and ($rHidDry.Output -match 'VID_37D7&PID_2501') -and ($rHidDry.Output -match '--cloak-off') -and ($rHidDry.Output -match 'WOULD_RUN')) $rHidDry.Output
Assert-True 'restore-hidhide dry-run preserves app allowlist (no app-unreg)' (($rHidDry.Output -match 'App allowlist left unchanged') -and -not ($rHidDry.Output -match '--app-unreg')) $rHidDry.Output

$rHidAdmin = Invoke-RouterScript -ScriptPath $restoreHid -Arguments @('-MockStatePath', $cloakOn)
Assert-True 'restore-hidhide requires Administrator without dry-run' (($rHidAdmin.ExitCode -eq 4) -and ($rHidAdmin.Output -match 'require Administrator') -and ($rHidAdmin.Output -match 'RESULT: REFUSED') -and -not ($rHidAdmin.Output -match 'EXEC:')) $rHidAdmin.Output

$rHidIdle = Invoke-RouterScript -ScriptPath $restoreHid -Arguments @('-MockStatePath', $idle)
Assert-True 'restore-hidhide idle mock is safe no-op' (($rHidIdle.ExitCode -eq 0) -and ($rHidIdle.Output -match 'safe default') -and ($rHidIdle.Output -match 'RESULT: OK \(no actions needed\)')) $rHidIdle.Output

$rHidDeg = Invoke-RouterScript -ScriptPath $restoreHid -Arguments @('-DryRun', '-MockStatePath', $degraded)
Assert-True 'restore-hidhide degraded mock refuses cleanly' (($rHidDeg.ExitCode -eq 2) -and ($rHidDeg.Output -match 'RESULT: REFUSED')) $rHidDeg.Output

Write-Output '--- Restore-Baseline ---'
$rRb = Invoke-RouterScript -ScriptPath $restoreBaseline -Arguments @('-DryRun', '-MockStatePath', $idle)
Assert-True 'restore-baseline dry-run runs both steps and prints service' (($rRb.ExitCode -eq 0) -and ($rRb.Output -match 'STEP 1: Stop-ApexLayers') -and ($rRb.Output -match 'STEP 2: Restore-HidHide') -and ($rRb.Output -match 'STEP 3: Service status') -and ($rRb.Output -match 'SERVICE:') -and ($rRb.Output -match 'RESULT: OK')) $rRb.Output
$rRbGame = Invoke-RouterScript -ScriptPath $restoreBaseline -Arguments @('-MockStatePath', $gameRunning)
Assert-True 'restore-baseline refuses while game is running' (($rRbGame.ExitCode -eq 2) -and ($rRbGame.Output -match 'RESULT: REFUSED') -and -not ($rRbGame.Output -match 'STEP 1:')) $rRbGame.Output

Write-Output '--- Apex5 entry ---'
$rApxStatus = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'status', '-MockStatePath', $idle)
Assert-True 'Apex5 status forwards to status view' (($rApxStatus.ExitCode -eq 0) -and ($rApxStatus.Output -match 'ADMIN:') -and ($rApxStatus.Output -match 'HIDHIDE:')) $rApxStatus.Output
$apxComSettings = New-TestTraySettings -Name 'apx-com.json' -SourceFixture $legacyFixture
$rApxCom = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'community', '-DryRun', '-MockStatePath', $idle, '-TraySettingsPath', $apxComSettings)
Assert-True 'Apex5 community dry-run forwards plan' (($rApxCom.ExitCode -eq 0) -and ($rApxCom.Output -match 'DRY_RUN=True') -and ($rApxCom.Output -match 'ApexSenseBridgeTray\.exe')) $rApxCom.Output
Assert-True 'Apex5 community dry-run forwards -TraySettingsPath' ($rApxCom.Output -match [regex]::Escape('Enable audio assist')) $rApxCom.Output
$rApxRestore = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'restore', '-DryRun', '-MockStatePath', $idle)
Assert-True 'Apex5 restore dry-run forwards baseline restore' (($rApxRestore.ExitCode -eq 0) -and ($rApxRestore.Output -match 'STEP 2: Restore-HidHide') -and ($rApxRestore.Output -match 'RESULT: OK')) $rApxRestore.Output
$rApxStop = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'stop', '-DryRun', '-MockStatePath', $asbActive)
Assert-True 'Apex5 stop dry-run plans stop-active-sessions' (($rApxStop.ExitCode -eq 0) -and ($rApxStop.Output -match 'stop-active-sessions')) $rApxStop.Output

Write-Output '--- play routing ---'
$gamesDir = Join-Path $script:TempDir 'games'
[void][System.IO.Directory]::CreateDirectory($gamesDir)
function New-TestGameExe {
    param([Parameter(Mandatory)][string]$Name)
    $path = Join-Path $gamesDir $Name
    [System.IO.File]::WriteAllBytes($path, [byte[]]@())
    return $path
}
$sbExe = New-TestGameExe 'SB-Win64-Shipping.exe'
$dsExe = New-TestGameExe 'ds.exe'
$htExe = New-TestGameExe 'HTGame.exe'
$wwExe = New-TestGameExe 'Wuthering Waves.exe'
$tlouExe = New-TestGameExe 'tlou-ii.exe'
$xcxExe = New-TestGameExe 'xcx.exe'
$fefwExe = New-TestGameExe 'fefw.exe'
$forzaExe = New-TestGameExe 'ForzaHorizon6.exe'
$unknownExe = New-TestGameExe 'unknown-game.exe'

if ($routeLoadOk) {
    $monitor = @(Get-ApexProp $table 'monitor_executables' @())
    $monitorOk = $true
    foreach ($needle in @('SB-Win64-Shipping.exe', 'ds.exe', 'HTGame.exe', 'xcx.exe', 'fefw.exe', 'Client-Win64-Shipping.exe')) {
        if ($needle -notin $monitor) { $monitorOk = $false }
    }
    Assert-True 'routes: monitor_executables covers installed games' $monitorOk ($monitor -join ',')
}

$rSb = Resolve-ApexRoute -RoutesTable $table -Executable $sbExe
Assert-True 'play map: Stellar Blade -> community' ($rSb.matched -and $rSb.mode -eq 'community' -and $rSb.route_id -eq 'stellar-blade-community') (Format-ApexRouteLine $rSb)
$rDs = Resolve-ApexRoute -RoutesTable $table -Executable $dsExe
Assert-True 'play map: ds.exe -> community' ($rDs.matched -and $rDs.mode -eq 'community' -and $rDs.route_id -eq 'death-stranding-dc-community') (Format-ApexRouteLine $rDs)
$rHt = Resolve-ApexRoute -RoutesTable $table -Executable $htExe
Assert-True 'play map: HTGame.exe -> community' ($rHt.matched -and $rHt.mode -eq 'community' -and $rHt.route_id -eq 'neverness-to-everness-community') (Format-ApexRouteLine $rHt)
$rWw = Resolve-ApexRoute -RoutesTable $table -Executable $wwExe
Assert-True 'play map: Wuthering Waves -> community' ($rWw.matched -and $rWw.mode -eq 'community' -and ($null -eq $rWw.official_submode) -and $rWw.route_id -eq 'wuthering-waves-community') (Format-ApexRouteLine $rWw)
$rTlou = Resolve-ApexRoute -RoutesTable $table -Executable $tlouExe
Assert-True 'play map: tlou-ii -> community' ($rTlou.matched -and $rTlou.mode -eq 'community' -and ($null -eq $rTlou.official_submode) -and $rTlou.route_id -eq 'tlou2-community') (Format-ApexRouteLine $rTlou)
$rXcx = Resolve-ApexRoute -RoutesTable $table -Executable $xcxExe
Assert-True 'play map: xcx -> passthrough' ($rXcx.matched -and $rXcx.mode -eq 'passthrough' -and $rXcx.route_id -eq 'xcx-passthrough') (Format-ApexRouteLine $rXcx)
$rFefw = Resolve-ApexRoute -RoutesTable $table -Executable $fefwExe
Assert-True 'play map: fefw -> passthrough' ($rFefw.matched -and $rFefw.mode -eq 'passthrough' -and $rFefw.route_id -eq 'fefw-passthrough') (Format-ApexRouteLine $rFefw)
$rUnknownExe = Resolve-ApexRoute -RoutesTable $table -Executable $unknownExe
Assert-True 'play map: unknown exe -> passthrough default' ((-not $rUnknownExe.matched) -and $rUnknownExe.mode -eq 'passthrough' -and $rUnknownExe.source -eq 'defaults') (Format-ApexRouteLine $rUnknownExe)

$rPlayNoPath = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-MockStatePath', $idle)
Assert-True 'play: missing -GamePath exits 2 and starts nothing' (($rPlayNoPath.ExitCode -eq 2) -and ($rPlayNoPath.Output -match 'GamePath is required') -and -not ($rPlayNoPath.Output -match 'PLAN:') -and -not ($rPlayNoPath.Output -match 'EXEC:')) $rPlayNoPath.Output
$missingGamePath = Join-Path $gamesDir 'does-not-exist.exe'
$rPlayBadPath = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $missingGamePath, '-MockStatePath', $idle)
Assert-True 'play: nonexistent -GamePath exits 2 and starts nothing' (($rPlayBadPath.ExitCode -eq 2) -and ($rPlayBadPath.Output -match 'GamePath not found') -and -not ($rPlayBadPath.Output -match 'PLAN:') -and -not ($rPlayBadPath.Output -match 'EXEC:')) $rPlayBadPath.Output

$playComSettings = New-TestTraySettings -Name 'play-com.json' -SourceFixture $legacyFixture
$playComHash = Get-TestSha256 $playComSettings
$rPlayCom = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $sbExe, '-DryRun', '-MockStatePath', $idle, '-TraySettingsPath', $playComSettings)
Assert-True 'play community: resolves route and forwards DryRun plan' (($rPlayCom.ExitCode -eq 0) -and ($rPlayCom.Output -match 'PLAY: game=SB-Win64-Shipping\.exe route_id=stellar-blade-community mode=community') -and ($rPlayCom.Output -match 'MODE=Community DRY_RUN=True') -and ($rPlayCom.Output -match 'ROUTE: matched=True route_id=stellar-blade-community mode=community')) $rPlayCom.Output
Assert-True 'play community: plans audio assist, Tray start and game launch' (($rPlayCom.Output -match 'Enable audio assist') -and ($rPlayCom.Output -match 'ApexSenseBridgeTray\.exe') -and ($rPlayCom.Output -match ('Start game: ' + [regex]::Escape($sbExe))) -and ($rPlayCom.Output -match 'RESULT: DRY_RUN')) $rPlayCom.Output
Assert-True 'play community: DryRun leaves settings untouched' (((Get-TestSha256 $playComSettings) -eq $playComHash) -and (@(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'play-com.json.bak.*').Count -eq 0)) $rPlayCom.Output

$rPlayOfficial = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $forzaExe, '-DryRun', '-MockStatePath', $idle)
Assert-True 'play official: resolves Forza mod example and forwards official preflight' (($rPlayOfficial.ExitCode -eq 0) -and ($rPlayOfficial.Output -match 'PLAY: game=ForzaHorizon6\.exe route_id=forza-horizon-6-official-mod mode=official') -and ($rPlayOfficial.Output -match 'MODE=Official') -and ($rPlayOfficial.Output -match 'official_submode=mod')) $rPlayOfficial.Output
Assert-True 'play official: never plans a game launch' (($rPlayOfficial.Output -match 'does not launch Space Station UI or the game automatically') -and -not ($rPlayOfficial.Output -match 'Start game:') -and -not ($rPlayOfficial.Output -match 'game-launch')) $rPlayOfficial.Output
$rPlayWw = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $wwExe, '-DryRun', '-MockStatePath', $idle, '-TraySettingsPath', $playComSettings)
Assert-True 'play community: Wuthering Waves resolves community and plans launch' (($rPlayWw.ExitCode -eq 0) -and ($rPlayWw.Output -match 'PLAY: game=Wuthering Waves\.exe route_id=wuthering-waves-community mode=community') -and ($rPlayWw.Output -match 'MODE=Community') -and ($rPlayWw.Output -match ('Start game: ' + [regex]::Escape($wwExe))) -and ($rPlayWw.Output -match 'RESULT: DRY_RUN')) $rPlayWw.Output
$rPlayTlou = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $tlouExe, '-DryRun', '-MockStatePath', $idle, '-TraySettingsPath', $playComSettings)
Assert-True 'play community: tlou-ii resolves community and plans launch' (($rPlayTlou.ExitCode -eq 0) -and ($rPlayTlou.Output -match 'PLAY: game=tlou-ii\.exe route_id=tlou2-community mode=community') -and ($rPlayTlou.Output -match 'MODE=Community') -and ($rPlayTlou.Output -match ('Start game: ' + [regex]::Escape($tlouExe))) -and ($rPlayTlou.Output -match 'RESULT: DRY_RUN')) $rPlayTlou.Output

$rPlayPass = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $xcxExe, '-DryRun', '-MockStatePath', $asbActive)
Assert-True 'play passthrough: resolves xcx and plans stop-active-sessions' (($rPlayPass.ExitCode -eq 0) -and ($rPlayPass.Output -match 'PLAY: game=xcx\.exe route_id=xcx-passthrough mode=passthrough') -and ($rPlayPass.Output -match 'MODE=Passthrough') -and ($rPlayPass.Output -match 'stop-active-sessions') -and ($rPlayPass.Output -match 'WOULD_RUN')) $rPlayPass.Output
Assert-True 'play passthrough: game launch follows the stop action' (($rPlayPass.Output -match ('Start game: ' + [regex]::Escape($xcxExe))) -and ($rPlayPass.Output.IndexOf('stop-active-sessions') -lt $rPlayPass.Output.IndexOf('Start game:'))) $rPlayPass.Output
$rPlayPassIdle = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $fefwExe, '-DryRun', '-MockStatePath', $idle)
Assert-True 'play passthrough: idle state skips stop but still plans launch' (($rPlayPassIdle.ExitCode -eq 0) -and ($rPlayPassIdle.Output -match '\[SKIP\]') -and ($rPlayPassIdle.Output -match 'No active ASB bridge') -and ($rPlayPassIdle.Output -match ('Start game: ' + [regex]::Escape($fefwExe)))) $rPlayPassIdle.Output
$rPlayUnknown = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $unknownExe, '-DryRun', '-MockStatePath', $idle)
Assert-True 'play unknown exe: defaults to passthrough and plans launch' (($rPlayUnknown.ExitCode -eq 0) -and ($rPlayUnknown.Output -match 'mode=passthrough source=defaults') -and ($rPlayUnknown.Output -match ('Start game: ' + [regex]::Escape($unknownExe)))) $rPlayUnknown.Output

$rPlayPassMock = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $xcxExe, '-MockStatePath', $asbActive)
Assert-True 'play passthrough: mock non-DryRun refuses and executes nothing' (($rPlayPassMock.ExitCode -eq 2) -and ($rPlayPassMock.Output -match 'mock state cannot execute real actions') -and -not ($rPlayPassMock.Output -match 'EXEC:') -and -not ($rPlayPassMock.Output -match 'started game')) $rPlayPassMock.Output
$rPlayGameRunning = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $xcxExe, '-MockStatePath', $gameRunning)
Assert-True 'play: running game is refused without DryRun' (($rPlayGameRunning.ExitCode -eq 2) -and ($rPlayGameRunning.Output -match 'Game process is running') -and -not ($rPlayGameRunning.Output -match 'EXEC:')) $rPlayGameRunning.Output
$rPlayGameRunningDry = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $xcxExe, '-DryRun', '-MockStatePath', $gameRunning)
Assert-True 'play: running game DryRun still exits 0 and does not plan launch' (($rPlayGameRunningDry.ExitCode -eq 0) -and ($rPlayGameRunningDry.Output -match 'real run would refuse') -and ($rPlayGameRunningDry.Output -match 'Game launch skipped') -and -not ($rPlayGameRunningDry.Output -match 'Start game:')) $rPlayGameRunningDry.Output

$rComGameRunningDry = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $sbExe, '-DryRun', '-MockStatePath', $gameRunning, '-TraySettingsPath', $playComSettings)
Assert-True 'play community blocker: running game DryRun skips launch' (($rComGameRunningDry.ExitCode -eq 0) -and ($rComGameRunningDry.Output -match 'Game launch skipped because the game is already running') -and -not ($rComGameRunningDry.Output -match 'Start game:')) $rComGameRunningDry.Output
$rComUiDry = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $sbExe, '-DryRun', '-MockStatePath', $uiRunning, '-TraySettingsPath', $playComSettings)
Assert-True 'play community blocker: Space Station UI open skips launch' (($rComUiDry.ExitCode -eq 0) -and ($rComUiDry.Output -match 'Space Station UI is running') -and ($rComUiDry.Output -match 'Game launch skipped because a blocker must be resolved first') -and -not ($rComUiDry.Output -match 'Start game:')) $rComUiDry.Output
$corruptSettings = New-TestTraySettings -Name 'block-corrupt.json' -Content '{not valid json'
$corruptHash = Get-TestSha256 $corruptSettings
$rComCorruptDry = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $sbExe, '-DryRun', '-MockStatePath', $idle, '-TraySettingsPath', $corruptSettings)
Assert-True 'play community blocker: invalid settings DryRun skips launch' (($rComCorruptDry.ExitCode -eq 0) -and ($rComCorruptDry.Output -match 'settings file cannot be used') -and ($rComCorruptDry.Output -match 'Game launch skipped because a blocker must be resolved first') -and -not ($rComCorruptDry.Output -match 'Start game:')) $rComCorruptDry.Output
$rComCorruptReal = Invoke-RouterScript -ScriptPath $apex5 -Arguments @('-Action', 'play', '-GamePath', $sbExe, '-MockStatePath', $idle, '-TraySettingsPath', $corruptSettings)
Assert-True 'play community blocker: invalid settings real run refuses without writing' (($rComCorruptReal.ExitCode -eq 2) -and ($rComCorruptReal.Output -match 'RESULT: REFUSED') -and -not ($rComCorruptReal.Output -match 'EXEC:') -and ((Get-TestSha256 $corruptSettings) -eq $corruptHash)) $rComCorruptReal.Output

Write-Output '--- failure propagation and test fault injection ---'
$rfNoMock = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Passthrough', '-GamePath', $xcxExe, '-TestFault', 'stop-exit-nonzero')
Assert-True 'fault injection: requires -MockStatePath and runs nothing' (($rfNoMock.ExitCode -eq 2) -and ($rfNoMock.Output -match 'test fault injection requires -MockStatePath') -and -not ($rfNoMock.Output -match 'EXEC:') -and -not ($rfNoMock.Output -match 'PLAN:')) $rfNoMock.Output

foreach ($stopFault in @('stop-ran-false', 'stop-timed-out', 'stop-exit-nonzero')) {
    $rfStop = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Passthrough', '-GamePath', $xcxExe, '-MockStatePath', $asbActive, '-TestFault', $stopFault)
    Assert-True ("stop fault ($stopFault): exits 3 and does not start game") (($rfStop.ExitCode -eq 3) -and ($rfStop.Output -match 'EXEC: stop-active-sessions') -and ($rfStop.Output -match 'ERROR: stop-active-sessions failed') -and ($rfStop.Output -match 'SKIP: not executed after the stop-active-sessions step failed: Start game:') -and -not ($rfStop.Output -match 'EXEC: started game') -and ($rfStop.Output -match [regex]::Escape('RESULT: ERROR (failed step(s): stop-active-sessions; game was not started)'))) $rfStop.Output
}
$rfStopPayload = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Passthrough', '-GamePath', $xcxExe, '-MockStatePath', $asbActive, '-TestFault', 'stop-ran-false')
Assert-True 'stop fault: ran=false is reported in exec and error lines' (($rfStopPayload.Output -match 'EXEC: stop-active-sessions ran=False') -and ($rfStopPayload.Output -match 'ERROR: stop-active-sessions failed \(ran=False')) $rfStopPayload.Output
$rfStopTimeout = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Passthrough', '-GamePath', $xcxExe, '-MockStatePath', $asbActive, '-TestFault', 'stop-timed-out')
Assert-True 'stop fault: timed_out is reported in exec and error lines' (($rfStopTimeout.Output -match 'timed_out=True') -and ($rfStopTimeout.Output -match 'ERROR: stop-active-sessions failed \(ran=True')) $rfStopTimeout.Output
$rfStopExit = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Passthrough', '-GamePath', $xcxExe, '-MockStatePath', $asbActive, '-TestFault', 'stop-exit-nonzero')
Assert-True 'stop fault: non-zero exit is reported in exec and error lines' (($rfStopExit.Output -match 'EXEC: stop-active-sessions ran=True exit=1 timed_out=False') -and ($rfStopExit.Output -match 'ERROR: stop-active-sessions failed \(ran=True exit=1 timed_out=False\)')) $rfStopExit.Output
$rfStopNoGame = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Stop', '-MockStatePath', $asbActive, '-TestFault', 'stop-exit-nonzero')
Assert-True 'stop fault without game: error says no game launch was planned' (($rfStopNoGame.ExitCode -eq 3) -and ($rfStopNoGame.Output -match [regex]::Escape('RESULT: ERROR (failed step(s): stop-active-sessions; no game launch was planned)'))) $rfStopNoGame.Output

$faultTraySettings = New-TestTraySettings -Name 'fault-tray.json' -SourceFixture $legacyFixture
$faultTrayHash = Get-TestSha256 $faultTraySettings
$rfTray = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-GamePath', $sbExe, '-MockStatePath', $idle, '-TraySettingsPath', $faultTraySettings, '-TestFault', 'tray-start-throws')
Assert-True 'tray fault: exits 3, skips game and reports Tray start' (($rfTray.ExitCode -eq 3) -and ($rfTray.Output -match 'ERROR: failed to start ASB Tray') -and ($rfTray.Output -match 'SKIP: not executed after the ASB Tray start step failed: Start game:') -and -not ($rfTray.Output -match 'EXEC: started game') -and -not ($rfTray.Output -match 'EXEC: started ASB Tray') -and ($rfTray.Output -match [regex]::Escape('RESULT: ERROR (failed step(s): ASB Tray start; game was not started)'))) $rfTray.Output
Assert-True 'tray fault: simulated settings step leaves file and backups untouched' (((Get-TestSha256 $faultTraySettings) -eq $faultTrayHash) -and (@(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'fault-tray.json.bak.*').Count -eq 0)) $rfTray.Output

$rfGame = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Passthrough', '-GamePath', $xcxExe, '-MockStatePath', $idle, '-TestFault', 'game-launch-throws')
Assert-True 'game launch fault: exits 3 and reports game not started' (($rfGame.ExitCode -eq 3) -and ($rfGame.Output -match 'ERROR: failed to start game') -and ($rfGame.Output -match [regex]::Escape('RESULT: ERROR (failed step(s): game launch; game was not started)')) -and -not ($rfGame.Output -match 'EXEC: started game')) $rfGame.Output

$rfGuard = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-GamePath', $sbExe, '-MockStatePath', $idle, '-TraySettingsPath', $faultTraySettings)
Assert-True 'mock guard still refuses default non-DryRun actions' (($rfGuard.ExitCode -eq 2) -and ($rfGuard.Output -match 'mock state cannot execute real actions') -and -not ($rfGuard.Output -match 'EXEC:')) $rfGuard.Output


Write-Output '--- tray settings: audio assist write path ---'
$legacyInfo = Get-ApexTraySettingsInfo -Path $legacyFixture
Assert-True 'settings info: legacy file is valid, audio off, apex5 rumble on' (($legacyInfo.exists) -and ($legacyInfo.valid) -and (-not $legacyInfo.audio_assist) -and ([bool]$legacyInfo.effective_apex5_rumble) -and ($legacyInfo.raw_sha256 -match '^[0-9a-f]{64}$')) ($legacyInfo | ConvertTo-Json -Compress)
$missingInfo = Get-ApexTraySettingsInfo -Path (Join-Path $script:TempDir 'does-not-exist.json')
Assert-True 'settings info: missing file is valid and defaults rumble on' (($missingInfo.valid) -and (-not $missingInfo.exists) -and ($null -eq $missingInfo.raw_sha256) -and ([bool]$missingInfo.effective_apex5_rumble)) ($missingInfo | ConvertTo-Json -Compress)
$rumbleOffInfo = Get-ApexTraySettingsInfo -Path $rumbleOffFixture
Assert-True 'settings info: apex5 EnableRumble=false wins over top-level true' (($rumbleOffInfo.valid) -and (-not [bool]$rumbleOffInfo.effective_apex5_rumble)) ($rumbleOffInfo | ConvertTo-Json -Compress)
$rumbleTopOnly = New-TestTraySettings -Name 'rumble-top.json' -Content '{"EnableRumble":false,"ControllerCalibrations":{"apex4":{"EnableRumble":true}}}'
$rumbleTopOnlyInfo = Get-ApexTraySettingsInfo -Path $rumbleTopOnly
Assert-True 'settings info: top-level EnableRumble=false applies when apex5 is absent' (($rumbleTopOnlyInfo.valid) -and (-not [bool]$rumbleTopOnlyInfo.effective_apex5_rumble)) ($rumbleTopOnlyInfo | ConvertTo-Json -Compress)
$rumbleNone = New-TestTraySettings -Name 'rumble-none.json' -Content '{"AudioAssist":false,"ControllerCalibrations":{"apex5":{}}}'
$rumbleNoneInfo = Get-ApexTraySettingsInfo -Path $rumbleNone
Assert-True 'settings info: missing rumble fields default to on' (($rumbleNoneInfo.valid) -and ([bool]$rumbleNoneInfo.effective_apex5_rumble)) ($rumbleNoneInfo | ConvertTo-Json -Compress)
$rumbleApex5Empty = New-TestTraySettings -Name 'rumble-apex5-empty.json' -Content '{"EnableRumble":false,"ControllerCalibrations":{"apex5":{}}}'
$rumbleApex5EmptyInfo = Get-ApexTraySettingsInfo -Path $rumbleApex5Empty
Assert-True 'settings info: apex5 object without EnableRumble defaults to on despite top-level false' (($rumbleApex5EmptyInfo.valid) -and ([bool]$rumbleApex5EmptyInfo.effective_apex5_rumble) -and ([string]$rumbleApex5EmptyInfo.effective_apex5_rumble_source -eq 'apex5-default')) ($rumbleApex5EmptyInfo | ConvertTo-Json -Compress)
$rumbleNullApex5 = New-TestTraySettings -Name 'rumble-null-apex5.json' -Content '{"EnableRumble":false,"ControllerCalibrations":{"apex5":null}}'
$rumbleNullApex5Info = Get-ApexTraySettingsInfo -Path $rumbleNullApex5
Assert-True 'settings info: null apex5 falls back to top-level EnableRumble=false' (($rumbleNullApex5Info.valid) -and (-not [bool]$rumbleNullApex5Info.effective_apex5_rumble) -and ([string]$rumbleNullApex5Info.effective_apex5_rumble_source -eq 'top-level')) ($rumbleNullApex5Info | ConvertTo-Json -Compress)
$badType = New-TestTraySettings -Name 'bad-type.json' -Content '{"AudioAssist":"true"}'
$badTypeInfo = Get-ApexTraySettingsInfo -Path $badType
Assert-True 'settings info: non-boolean AudioAssist is invalid' ((-not $badTypeInfo.valid) -and ($badTypeInfo.error -match 'AudioAssist')) ($badTypeInfo | ConvertTo-Json -Compress)
$lowerAssist = New-TestTraySettings -Name 'audio-lower.json' -Content '{"audioassist":false,"EnableRumble":true}'
$lowerAssistInfo = Get-ApexTraySettingsInfo -Path $lowerAssist
Assert-True 'settings info: lowercase audioassist is read as a valid boolean' (($lowerAssistInfo.valid) -and (-not [bool]$lowerAssistInfo.audio_assist)) ($lowerAssistInfo | ConvertTo-Json -Compress)
$lowerAssistResult = Set-ApexTrayAudioAssist -Path $lowerAssist
$lowerAssistText = [System.IO.File]::ReadAllText($lowerAssist)
$lowerAssistNode = ConvertFrom-JsonSafe $lowerAssistText
Assert-True 'settings write: lowercase audioassist key is set to true and verifies' (($lowerAssistResult.ok) -and ($lowerAssistResult.status -eq 'updated') -and ($null -ne $lowerAssistNode) -and ([bool]$lowerAssistNode.audioassist) -and (-not ($lowerAssistText -match '(?i)audioassist"\s*:\s*false'))) ($lowerAssistResult | ConvertTo-Json -Compress)
$lowerAssistInfoAfter = Get-ApexTraySettingsInfo -Path $lowerAssist
Assert-True 'settings write: lowercase audioassist file reads back as enabled' (($lowerAssistInfoAfter.valid) -and ([bool]$lowerAssistInfoAfter.audio_assist)) ($lowerAssistInfoAfter | ConvertTo-Json -Compress)

$writePath = New-TestTraySettings -Name 'write.json' -SourceFixture $legacyFixture
$originalBytes = [System.IO.File]::ReadAllBytes($writePath)
$originalHash = Get-ApexBytesSha256 -Bytes $originalBytes
$writeResult = Set-ApexTrayAudioAssist -Path $writePath
Assert-True 'settings write: succeeds without DryRun' (($writeResult.ok) -and ($writeResult.status -eq 'updated')) ($writeResult | ConvertTo-Json -Compress)
$writeText = [System.IO.File]::ReadAllText($writePath)
$writeNode = ConvertFrom-JsonSafe $writeText
Assert-True 'settings write: AudioAssist is true and other fields survive' (($null -ne $writeNode) -and ([bool]$writeNode.AudioAssist) -and ([bool]$writeNode.EnableRumble) -and ([string]$writeNode.GameExecutables.samplegame -eq 'C:\Games\Sample\Game.exe') -and ([int]$writeNode.ApexProfileSlots.samplegame -eq 3) -and (@($writeNode.ExcludedGames).Count -eq 1) -and ([int]$writeNode.GameTunings.samplegame.TriggerStrengthPercent -eq 80) -and ($null -ne $writeNode.ControllerCalibrations.apex5) -and (@($writeNode.FutureUnknownField.keep).Count -eq 3) -and (-not ($writeText -match 'AudioAssist"\s*:\s*false'))) $writeText
Assert-True 'settings write: reports before/after SHA-256 and backup hash' (($writeResult.sha_before -eq $originalHash) -and ($writeResult.sha_after -match '^[0-9a-f]{64}$') -and ($writeResult.backup_sha256 -eq $originalHash)) ($writeResult | ConvertTo-Json -Compress)
$restorePath = [string]$writeResult.backup_path
$restoreSidecar = $restorePath + '.sha256'
Assert-True 'settings write: backup exists and equals original bytes' ((Test-Path -LiteralPath $restorePath) -and ((Get-ApexBytesSha256 -Bytes ([System.IO.File]::ReadAllBytes($restorePath))) -eq $originalHash)) $restorePath
Assert-True 'settings write: sidecar .sha256 matches original hash' ((Test-Path -LiteralPath $restoreSidecar) -and ((Read-ApexJsonText -Path $restoreSidecar) -match [regex]::Escape($originalHash))) $restoreSidecar
Assert-True 'settings write: no temp file remains' (@(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'write.json.tmp.*').Count -eq 0) ''
Assert-True 'settings write: semantic difference is only AudioAssist' (Test-ApexTraySettingsEquivalentWithoutAudioAssist -ExpectedJson ([System.Text.Encoding]::UTF8.GetString($originalBytes)) -ActualJson $writeText) ''
$secondResult = Set-ApexTrayAudioAssist -Path $writePath
$backupCountAfterSecond = @(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'write.json.bak.*' | Where-Object { $_.Name -notmatch '\.sha256$' }).Count
Assert-True 'settings write: rerun is an idempotent no-op without a new backup' (($secondResult.ok) -and ($secondResult.status -eq 'skipped') -and ($backupCountAfterSecond -eq 1)) ($secondResult | ConvertTo-Json -Compress)

$corruptPath = New-TestTraySettings -Name 'corrupt.json' -Content '{"AudioAssist": true,'
$corruptBefore = Get-TestSha256 $corruptPath
$corruptResult = Set-ApexTrayAudioAssist -Path $corruptPath
Assert-True 'settings write: corrupt JSON is refused and left untouched' ((-not $corruptResult.ok) -and ((Get-TestSha256 $corruptPath) -eq $corruptBefore) -and (@(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'corrupt.json.bak.*').Count -eq 0)) ($corruptResult | ConvertTo-Json -Compress)
$arrayPath = New-TestTraySettings -Name 'array.json' -Content '[1,2,3]'
$arrayResult = Set-ApexTrayAudioAssist -Path $arrayPath
Assert-True 'settings write: non-object JSON root is refused' (-not $arrayResult.ok) ($arrayResult | ConvertTo-Json -Compress)

$newPath = Join-Path $script:TempDir 'created.json'
$newDry = Set-ApexTrayAudioAssist -Path $newPath -DryRun
Assert-True 'settings create: DryRun creates no file' (($newDry.ok) -and ($newDry.status -eq 'would_create') -and (-not (Test-Path -LiteralPath $newPath))) ($newDry | ConvertTo-Json -Compress)
$newResult = Set-ApexTrayAudioAssist -Path $newPath
$newText = if (Test-Path -LiteralPath $newPath) { [System.IO.File]::ReadAllText($newPath) } else { '' }
$newNode = ConvertFrom-JsonSafe $newText
$defaultsOk = $false
if ($null -ne $newNode) {
    $defaultsOk = ([bool]$newNode.AutoDetectGames) -and ([bool]$newNode.TriggerOnAdaptiveTriggers) -and ([bool]$newNode.TriggerOnHapticFeedback) -and ([bool]$newNode.EnableNotifications) -and ([bool]$newNode.EnableRumble) -and (-not [bool]$newNode.SyncLightbar) -and ([bool]$newNode.ZoneEmulation) -and ([bool]$newNode.Apex6Rate2kHz) -and ([bool]$newNode.AudioAssist) -and ([int]$newNode.HapticThresholdPercent -eq 12) -and ([int]$newNode.TriggerStrengthPercent -eq 100) -and ([int]$newNode.VibrationStrengthPercent -eq 100) -and ([int]$newNode.Apex4GyroStrengthPercent -eq 100) -and ([int]$newNode.Apex4GyroYawStrengthPercent -eq 100) -and (@($newNode.GameExecutables.PSObject.Properties).Count -eq 0) -and ([int]$newNode.InitializationTimeoutSeconds -eq 20) -and ([string]$newNode.Language -eq 'auto') -and ([bool]$newNode.SendVersionStats) -and ($null -eq $newNode.InstallId) -and (-not [bool]$newNode.SupportHintShown) -and (@($newNode.ExcludedGames).Count -eq 0) -and (@($newNode.ManualFixAllowedGames).Count -eq 0) -and (@($newNode.ApexProfileSlots.PSObject.Properties).Count -eq 0) -and (@($newNode.GameTunings.PSObject.Properties).Count -eq 0) -and ($null -eq $newNode.ControllerCalibrations) -and ($null -eq $newNode.SelectedControllerKey) -and ($null -eq $newNode.UpdateAttemptVersion) -and ($null -eq $newNode.UpdatePackageFailedVersion)
}
Assert-True 'settings create: full default object with AudioAssist=true, no backup' (($newResult.ok) -and ($newResult.status -eq 'created') -and ($newResult.created) -and ([bool]$newNode.AudioAssist) -and $defaultsOk -and (@(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'created.json.bak.*').Count -eq 0)) $newText

Write-Output '--- tray settings: community integration ---'
$trayRunOff = New-TestTraySettings -Name 'tray-off.json' -SourceFixture $legacyFixture
$trayRunOffHash = Get-TestSha256 $trayRunOff
$rTrayOff = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-MockStatePath', $asbActive, '-TraySettingsPath', $trayRunOff)
Assert-True 'tray running + audio off: real run refuses with manual-exit hint' (($rTrayOff.ExitCode -eq 2) -and ($rTrayOff.Output -match 'RESULT: REFUSED') -and ($rTrayOff.Output -match 'Exit ASB Tray manually') -and (-not ($rTrayOff.Output -match 'EXEC:'))) $rTrayOff.Output
Assert-True 'tray running + audio off: settings untouched and no backup' (((Get-TestSha256 $trayRunOff) -eq $trayRunOffHash) -and (@(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'tray-off.json.bak.*').Count -eq 0)) $rTrayOff.Output
$rTrayOffDry = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-DryRun', '-MockStatePath', $asbActive, '-TraySettingsPath', $trayRunOff)
Assert-True 'tray running + audio off: DryRun reports blocked and exit 0' (($rTrayOffDry.ExitCode -eq 0) -and ($rTrayOffDry.Output -match '\[BLOCKED\]') -and ($rTrayOffDry.Output -match 'real run would refuse') -and (-not ($rTrayOffDry.Output -match '\[WOULD_RUN\] Enable audio assist'))) $rTrayOffDry.Output

$trayRunOn = New-TestTraySettings -Name 'tray-on.json' -Content '{"AudioAssist":true,"EnableRumble":true}'
$trayRunOnHash = Get-TestSha256 $trayRunOn
$rTrayOn = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-MockStatePath', $asbActive, '-TraySettingsPath', $trayRunOn)
Assert-True 'tray running + audio on: no write, no start, warns it cannot confirm load' (($rTrayOn.ExitCode -eq 0) -and ($rTrayOn.Output -match 'RESULT: OK') -and ($rTrayOn.Output -match 'cannot confirm') -and (-not ($rTrayOn.Output -match 'EXEC:')) -and ((Get-TestSha256 $trayRunOn) -eq $trayRunOnHash)) $rTrayOn.Output

$rumbleOffPath = New-TestTraySettings -Name 'rumble-off-copy.json' -SourceFixture $rumbleOffFixture
$rumbleOffHash = Get-TestSha256 $rumbleOffPath
$rRumbleOff = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-MockStatePath', $idle, '-TraySettingsPath', $rumbleOffPath)
Assert-True 'apex5 rumble off: real run refuses before writing' (($rRumbleOff.ExitCode -eq 2) -and ($rRumbleOff.Output -match 'grip rumble is disabled') -and ((Get-TestSha256 $rumbleOffPath) -eq $rumbleOffHash) -and (@(Get-ChildItem -LiteralPath $script:TempDir -File -Filter 'rumble-off-copy.json.bak.*').Count -eq 0)) $rRumbleOff.Output
$rRumbleOffDry = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-DryRun', '-MockStatePath', $idle, '-TraySettingsPath', $rumbleOffPath)
Assert-True 'apex5 rumble off: DryRun reports it and keeps exit 0' (($rRumbleOffDry.ExitCode -eq 0) -and ($rRumbleOffDry.Output -match 'grip rumble is disabled') -and ($rRumbleOffDry.Output -match 'real run would refuse')) $rRumbleOffDry.Output
Assert-True 'apex5 rumble off: DryRun blocks the settings write and says RESULT would refuse' (($rRumbleOffDry.ExitCode -eq 0) -and ($rRumbleOffDry.Output -match 'RESULT: DRY_RUN \(real run would refuse') -and ($rRumbleOffDry.Output -match 'ControllerCalibrations\.apex5\.EnableRumble=false') -and (-not ($rRumbleOffDry.Output -match '\[WOULD_RUN\] Enable audio assist'))) $rRumbleOffDry.Output
$rumbleTopOffPath = New-TestTraySettings -Name 'rumble-top-off.json' -Content '{"AudioAssist":false,"EnableRumble":false,"ControllerCalibrations":{"apex4":{"EnableRumble":true}}}'
$rRumbleTopOff = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-MockStatePath', $idle, '-TraySettingsPath', $rumbleTopOffPath)
Assert-True 'top-level rumble off: refusal names the migrated top-level source' (($rRumbleTopOff.ExitCode -eq 2) -and ($rRumbleTopOff.Output -match 'grip rumble is disabled') -and ($rRumbleTopOff.Output -match 'top-level EnableRumble=false') -and (-not ($rRumbleTopOff.Output -match 'ControllerCalibrations\.apex5\.EnableRumble=false'))) $rRumbleTopOff.Output

$corruptInt = New-TestTraySettings -Name 'corrupt-int.json' -Content '{"AudioAssist": '
$rCorruptInt = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-MockStatePath', $idle, '-TraySettingsPath', $corruptInt)
Assert-True 'community: corrupt settings file is a blocker before any action' (($rCorruptInt.ExitCode -eq 2) -and ($rCorruptInt.Output -match 'cannot be used') -and ($rCorruptInt.Output -match 'will not rewrite JSON')) $rCorruptInt.Output

$missingCom = Join-Path $script:TempDir 'missing-com.json'
$rMissingDry = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-DryRun', '-MockStatePath', $idle, '-TraySettingsPath', $missingCom)
Assert-True 'community: missing settings DryRun plans creation and creates no file' (($rMissingDry.ExitCode -eq 0) -and ($rMissingDry.Output -match 'Create ASB Tray settings') -and (-not (Test-Path -LiteralPath $missingCom))) $rMissingDry.Output

$existingCom = New-TestTraySettings -Name 'existing-com.json' -SourceFixture $legacyFixture
$rExisting = Invoke-RouterScript -ScriptPath $setMode -Arguments @('-Mode', 'Community', '-MockStatePath', $idle, '-TraySettingsPath', $existingCom)
Assert-True 'community: existing settings action is still gated by the mock guard' (($rExisting.ExitCode -eq 2) -and ($rExisting.Output -match 'mock state cannot execute real actions') -and (-not (Test-Path -LiteralPath ($existingCom + '.bak.x')))) $rExisting.Output

Write-Output '--- tray settings: restore script ---'
$restoreSettings = New-TestTraySettings -Name 'restore-target.json' -Content '{"AudioAssist":true,"EnableRumble":true,"ControllerCalibrations":{"apex5":{"EnableRumble":true}}}'
$restoreDryHash = Get-TestSha256 $restoreSettings
$restoreDry = Invoke-RouterScript -ScriptPath $restoreTraySettings -Arguments @('-BackupPath', $restorePath, '-SettingsPath', $restoreSettings, '-DryRun', '-MockStatePath', $idle)
Assert-True 'restore settings: DryRun prints plan without changing the file' (($restoreDry.ExitCode -eq 0) -and ($restoreDry.Output -match 'WOULD_RESTORE') -and ($restoreDry.Output -match 'RESULT: DRY_RUN') -and ((Get-TestSha256 $restoreSettings) -eq $restoreDryHash)) $restoreDry.Output
$restoreReal = Invoke-RouterScript -ScriptPath $restoreTraySettings -Arguments @('-BackupPath', $restorePath, '-SettingsPath', $restoreSettings, '-MockStatePath', $idle)
$restoredText = if (Test-Path -LiteralPath $restoreSettings) { [System.IO.File]::ReadAllText($restoreSettings) } else { '' }
$restoredNode = ConvertFrom-JsonSafe $restoredText
Assert-True 'restore settings: real run restores original bytes (AudioAssist back to absent)' (($restoreReal.ExitCode -eq 0) -and ($restoreReal.Output -match 'RESULT: OK') -and ((Get-TestSha256 $restoreSettings) -eq $originalHash) -and (-not ($restoredNode.PSObject.Properties.Name -contains 'AudioAssist')) -and ([bool]$restoredNode.EnableRumble)) $restoreReal.Output

$restoreAsb = Invoke-RouterScript -ScriptPath $restoreTraySettings -Arguments @('-BackupPath', $restorePath, '-SettingsPath', $restoreSettings, '-MockStatePath', $asbActive)
Assert-True 'restore settings: refuses while Tray is running' (($restoreAsb.ExitCode -eq 2) -and ($restoreAsb.Output -match 'ASB Tray is running')) $restoreAsb.Output

$tamperedSidecar = New-TestTraySettings -Name 'tampered-backup.json.bak.20260101-000000000.deadbeefdead' -SourceFixture $legacyFixture
[System.IO.File]::WriteAllText(($tamperedSidecar + '.sha256'), ('0000000000000000000000000000000000000000000000000000000000000000  ' + [System.IO.Path]::GetFileName($tamperedSidecar) + "`n"), [System.Text.UTF8Encoding]::new($false))
$tamperTarget = New-TestTraySettings -Name 'tamper-target.json' -SourceFixture $legacyFixture
$tamperTargetHash = Get-TestSha256 $tamperTarget
$rTamper = Invoke-RouterScript -ScriptPath $restoreTraySettings -Arguments @('-BackupPath', $tamperedSidecar, '-SettingsPath', $tamperTarget, '-MockStatePath', $idle)
Assert-True 'restore settings: tampered sidecar is refused and target unchanged' (($rTamper.ExitCode -eq 2) -and ($rTamper.Output -match 'do not match the .sha256 sidecar') -and ((Get-TestSha256 $tamperTarget) -eq $tamperTargetHash)) $rTamper.Output

Write-Output '--- tray settings: cleanup ---'
try {
    Remove-Item -LiteralPath $script:TempDir -Recurse -Force
} catch {
    Write-Output ('WARN: temp cleanup failed: ' + $_.Exception.Message)
}

Write-Output ("SUMMARY: pass=" + $script:Pass + " fail=" + $script:Fail)
if ($script:Fail -gt 0) {
    Write-Output 'RESULT: FAIL'
    foreach ($f in $script:Failures) { Write-Output ("FAILED: " + $f) }
    exit 1
}
Write-Output 'RESULT: PASS'
exit 0
