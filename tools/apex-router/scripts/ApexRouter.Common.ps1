#requires -Version 7.0
# Shared read-only helpers for Apex Router first-version skeleton.
# Source file must remain ASCII only.

function Get-ApexProp {
    [CmdletBinding()]
    param(
        [AllowNull()][object]$Object,
        [Parameter(Mandatory)][string]$Name,
        [AllowNull()][object]$Default = $null
    )
    if ($null -eq $Object) { return $Default }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $Default
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $Default }
    return $prop.Value
}

# Preserves raw value shape (including empty/single-element arrays and scalar strings).
# Use without @() wrapping when array type validation matters.
function Get-ApexPropRaw {
    param(
        [AllowNull()][object]$Object,
        [Parameter(Mandatory)][string]$Name,
        [AllowNull()][object]$Default = $null
    )
    if ($null -eq $Object) { return ,$Default }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return ,($Object[$Name]) }
        return ,$Default
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop) { return ,$Default }
    return ,$prop.Value
}

function Test-ApexIsAdmin {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = [Security.Principal.WindowsPrincipal]::new($identity)
        return [bool]$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Get-ApexExeName {
    param([AllowNull()][string]$PathOrName)
    if ([string]::IsNullOrWhiteSpace($PathOrName)) { return '' }
    $t = $PathOrName.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($t)) { return '' }
    try {
        return [System.IO.Path]::GetFileName($t)
    } catch {
        return $t
    }
}

function Test-ApexExeMatches {
    param([AllowNull()][string]$Left, [AllowNull()][string]$Right)
    $l = Get-ApexExeName $Left
    $r = Get-ApexExeName $Right
    if ([string]::IsNullOrWhiteSpace($l) -or [string]::IsNullOrWhiteSpace($r)) { return $false }
    if ($l -ieq $r) { return $true }
    $lBase = if ($l -match '(?i)\.exe$') { $l.Substring(0, $l.Length - 4) } else { $l }
    $rBase = if ($r -match '(?i)\.exe$') { $r.Substring(0, $r.Length - 4) } else { $r }
    return ($lBase -ieq $rBase)
}

function Test-ApexRouteTable {
    param([AllowNull()][object]$Table)
    $errors = [System.Collections.Generic.List[string]]::new()
    if ($null -eq $Table) {
        $errors.Add('Route table is null.')
        return @($errors.ToArray())
    }
    $sv = Get-ApexProp $Table 'schema_version' $null
    $svInt = 0
    if ($null -eq $sv -or -not [int]::TryParse([string]$sv, [ref]$svInt) -or $svInt -ne 1) {
        $errors.Add('schema_version must be 1.')
    }
    $validModes = @('official', 'community', 'passthrough')
    $validSubmodes = @('ds', 'standard', 'mod')

    $defaults = Get-ApexPropRaw $Table 'defaults' $null
    if ($null -ne $defaults) {
        $defMode = Get-ApexPropRaw $defaults 'mode' $null
        $defModeNorm = if ($defMode -is [string]) { $defMode.ToLowerInvariant() } else { '' }
        if ($defModeNorm -notin $validModes) {
            $errors.Add('defaults.mode must be official, community, or passthrough.')
        } else {
            $defSub = Get-ApexPropRaw $defaults 'official_submode' $null
            if ($defModeNorm -eq 'official') {
                $defSubNorm = if ($defSub -is [string]) { $defSub.ToLowerInvariant() } else { '' }
                if ($defSubNorm -notin $validSubmodes) {
                    $errors.Add('defaults.official_submode must be ds, standard, or mod when defaults.mode is official.')
                }
            } elseif ($null -ne $defSub -and -not [string]::IsNullOrWhiteSpace([string]$defSub)) {
                $errors.Add('defaults.official_submode must be null when defaults.mode is not official.')
            }
        }
    }

    $monitor = Get-ApexPropRaw $Table 'monitor_executables' $null
    if ($null -ne $monitor) {
        if ($monitor -is [string] -or -not ($monitor -is [System.Collections.IEnumerable])) {
            $errors.Add('monitor_executables must be an array.')
        } else {
            foreach ($m in @($monitor)) {
                if ($m -isnot [string] -or [string]::IsNullOrWhiteSpace($m)) {
                    $errors.Add('monitor_executables entries must be non-empty strings.')
                } elseif ($m.Trim() -match '[\\/]') {
                    $errors.Add("monitor_executables entry must be an executable name, not a path: $m")
                }
            }
        }
    }

    $routes = Get-ApexPropRaw $Table 'routes' $null
    if ($null -eq $routes -or $routes -is [string] -or -not ($routes -is [System.Collections.IEnumerable])) {
        $errors.Add('routes must be an array.')
        return @($errors.ToArray())
    }
    $routeArray = @($routes)
    if ($routeArray.Count -eq 0) { $errors.Add('routes must not be empty.') }

    $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $exeOwners = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $idx = 0
    foreach ($route in $routeArray) {
        $prefix = "routes[$idx]"
        $idx++
        if ($null -eq $route) {
            $errors.Add("$prefix is null.")
            continue
        }
        $id = Get-ApexPropRaw $route 'id' $null
        if ($id -isnot [string] -or [string]::IsNullOrWhiteSpace($id)) {
            $errors.Add("$prefix.id must be a non-empty string.")
        } elseif (-not $ids.Add($id)) {
            $errors.Add("$prefix.id is duplicated: $id")
        }
        $mode = Get-ApexPropRaw $route 'mode' $null
        $modeNorm = if ($mode -is [string]) { $mode.ToLowerInvariant() } else { '' }
        if ($modeNorm -notin $validModes) {
            $errors.Add("$prefix.mode must be official, community, or passthrough.")
        }
        $sub = Get-ApexPropRaw $route 'official_submode' $null
        if ($modeNorm -eq 'official') {
            $subNorm = if ($sub -is [string]) { $sub.ToLowerInvariant() } else { '' }
            if ($subNorm -notin $validSubmodes) {
                $errors.Add("$prefix.official_submode must be ds, standard, or mod when mode is official.")
            }
        } elseif ($null -ne $sub -and -not [string]::IsNullOrWhiteSpace([string]$sub)) {
            $errors.Add("$prefix.official_submode must be null when mode is not official.")
        }
        $exes = Get-ApexPropRaw $route 'executables' $null
        if ($null -eq $exes -or $exes -is [string] -or -not ($exes -is [System.Collections.IEnumerable])) {
            $errors.Add("$prefix.executables must be an array.")
        } else {
            $exeArr = @($exes)
            if ($exeArr.Count -eq 0) { $errors.Add("$prefix.executables must not be empty.") }
            foreach ($exe in $exeArr) {
                if ($exe -isnot [string] -or [string]::IsNullOrWhiteSpace($exe)) {
                    $errors.Add("$prefix.executables entries must be non-empty strings.")
                    continue
                }
                $trim = $exe.Trim()
                if ($trim -match '[\\/]') {
                    $errors.Add("$prefix.executables entry must be an executable name, not a path: $trim")
                    continue
                }
                $key = (Get-ApexExeName $trim).ToLowerInvariant()
                if ($exeOwners.ContainsKey($key)) {
                    $errors.Add("$prefix.executables entry '$trim' is already owned by route '$($exeOwners[$key])'.")
                } else {
                    $exeOwners[$key] = if ($id -is [string] -and -not [string]::IsNullOrWhiteSpace($id)) { $id } else { $prefix }
                }
            }
        }
        $notes = Get-ApexPropRaw $route 'notes' $null
        if ($notes -isnot [string] -or [string]::IsNullOrWhiteSpace($notes)) {
            $errors.Add("$prefix.notes must be a non-empty string.")
        }
    }
    return @($errors.ToArray())
}

function Read-ApexRoutes {
    param([Parameter(Mandatory)][string]$Root)
    $path = Join-Path (Join-Path $Root 'config') 'routes.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Routes config not found: $path"
    }
    $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) {
        throw "Routes config is empty: $path"
    }
    try {
        $table = $raw | ConvertFrom-Json -ErrorAction Stop
    } catch {
        throw "Routes config JSON parse failed: $($_.Exception.Message)"
    }
    $errors = @(Test-ApexRouteTable $table)
    if ($errors.Count -gt 0) {
        throw ("Routes config validation failed: " + ($errors -join '; '))
    }
    return $table
}

function Get-ApexDefaultRoute {
    param([AllowNull()][object]$RoutesTable)
    $defaults = Get-ApexProp $RoutesTable 'defaults' $null
    $mode = [string](Get-ApexProp $defaults 'mode' 'passthrough')
    if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'passthrough' }
    $sub = Get-ApexProp $defaults 'official_submode' $null
    $notes = [string](Get-ApexProp $defaults 'notes' 'Default route for unmatched executables.')
    $source = if ($null -eq $defaults) { 'fallback' } else { 'defaults' }
    return [pscustomobject]@{
        matched = $false
        route_id = $null
        mode = $mode.ToLowerInvariant()
        official_submode = $sub
        executables = @()
        notes = $notes
        source = $source
    }
}

function Resolve-ApexRoute {
    param(
        [AllowNull()][object]$RoutesTable,
        [AllowNull()][string]$Executable
    )
    $exeName = Get-ApexExeName $Executable
    if ([string]::IsNullOrWhiteSpace($exeName)) {
        return Get-ApexDefaultRoute $RoutesTable
    }
    $routes = @(Get-ApexProp $RoutesTable 'routes' @())
    foreach ($route in $routes) {
        $exes = @(Get-ApexProp $route 'executables' @())
        foreach ($exe in $exes) {
            if (Test-ApexExeMatches -Left ([string]$exe) -Right $exeName) {
                $mode = ([string](Get-ApexProp $route 'mode' 'passthrough')).ToLowerInvariant()
                return [pscustomobject]@{
                    matched = $true
                    route_id = Get-ApexProp $route 'id' $null
                    mode = $mode
                    official_submode = Get-ApexProp $route 'official_submode' $null
                    executables = @($exes)
                    notes = [string](Get-ApexProp $route 'notes' '')
                    source = 'route'
                }
            }
        }
    }
    return Get-ApexDefaultRoute $RoutesTable
}

function Format-ApexRouteLine {
    param([AllowNull()][object]$Route)
    if ($null -eq $Route) { return 'ROUTE: none' }
    $sub = Get-ApexProp $Route 'official_submode' $null
    $subText = if ($null -eq $sub -or [string]::IsNullOrWhiteSpace([string]$sub)) { '-' } else { [string]$sub }
    return ("ROUTE: matched={0} route_id={1} mode={2} official_submode={3} source={4} notes={5}" -f (Get-ApexProp $Route 'matched' $false), (Get-ApexProp $Route 'route_id' '-'), (Get-ApexProp $Route 'mode' '-'), $subText, (Get-ApexProp $Route 'source' '-'), (Get-ApexProp $Route 'notes' ''))
}

function Get-ApexMonitorExecutables {
    param([AllowNull()][object]$RoutesTable)
    $result = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($route in @(Get-ApexProp $RoutesTable 'routes' @())) {
        foreach ($exe in @(Get-ApexProp $route 'executables' @())) {
            if ($exe -is [string] -and -not [string]::IsNullOrWhiteSpace($exe)) {
                $trim = $exe.Trim()
                if ($seen.Add($trim)) { $result.Add($trim) }
            }
        }
    }
    foreach ($exe in @(Get-ApexProp $RoutesTable 'monitor_executables' @())) {
        if ($exe -is [string] -and -not [string]::IsNullOrWhiteSpace($exe)) {
            $trim = $exe.Trim()
            if ($seen.Add($trim)) { $result.Add($trim) }
        }
    }
    return @($result.ToArray())
}

function Find-ApexFirstExistingFile {
    param(
        [AllowNull()][string[]]$CandidateDirs,
        [Parameter(Mandatory)][string]$FileName
    )
    $candidates = [System.Collections.Generic.List[string]]::new()
    foreach ($dir in @($CandidateDirs)) {
        if ([string]::IsNullOrWhiteSpace($dir)) { continue }
        $candidates.Add((Join-Path $dir $FileName))
    }
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            return [pscustomobject]@{ path = $path; dir = (Split-Path -Parent $path); exists = $true }
        }
    }
    if ($candidates.Count -gt 0) {
        return [pscustomobject]@{ path = $candidates[0]; dir = (Split-Path -Parent $candidates[0]); exists = $false }
    }
    return [pscustomobject]@{ path = ''; dir = ''; exists = $false }
}

function Get-ApexPaths {
    param(
        [Parameter(Mandatory)][string]$Root,
        [AllowNull()][object]$RoutesTable = $null
    )
    $pathsObj = Get-ApexProp $RoutesTable 'paths' $null
    $asbCandidates = @(Get-ApexProp $pathsObj 'asb_candidates' @('E:\ApexSenseBridge-Pulse'))
    if ($asbCandidates.Count -eq 0) { $asbCandidates = @('E:\ApexSenseBridge-Pulse') }
    $hid = [string](Get-ApexProp $pathsObj 'hidhide_cli' 'C:\Program Files\Nefarius Software Solutions\HidHide\x64\HidHideCLI.exe')
    $official = [string](Get-ApexProp $pathsObj 'official_game_table' 'C:\Program Files\Flydigi Space Station\Configs\Controller\Trigger\adapterTriggerGames.json')
    $spaceDir = [string](Get-ApexProp $pathsObj 'space_station_dir' 'C:\Program Files\Flydigi Space Station')
    $fxPortRaw = Get-ApexProp $pathsObj 'fx_port' 3241
    $fxPort = 3241
    try { $fxPort = [int]$fxPortRaw } catch { $fxPort = 3241 }
    $tray = Find-ApexFirstExistingFile -CandidateDirs $asbCandidates -FileName 'ApexSenseBridgeTray.exe'
    $engine = Find-ApexFirstExistingFile -CandidateDirs $asbCandidates -FileName 'ApexSenseBridge.exe'
    $control = Find-ApexFirstExistingFile -CandidateDirs $asbCandidates -FileName 'ApexSenseBridgeControl.exe'
    $hidExists = $false
    if (-not [string]::IsNullOrWhiteSpace($hid)) { $hidExists = Test-Path -LiteralPath $hid -PathType Leaf }
    $officialExists = $false
    if (-not [string]::IsNullOrWhiteSpace($official)) { $officialExists = Test-Path -LiteralPath $official -PathType Leaf }
    return [pscustomobject]@{
        root = $Root
        asb_candidates = @($asbCandidates)
        asb_tray_path = $tray.path
        asb_tray_dir = $tray.dir
        asb_tray_exists = [bool]$tray.exists
        asb_engine_path = $engine.path
        asb_engine_dir = $engine.dir
        asb_engine_exists = [bool]$engine.exists
        asb_control_path = $control.path
        asb_control_dir = $control.dir
        asb_control_exists = [bool]$control.exists
        hidhide_cli = $hid
        hidhide_cli_exists = [bool]$hidExists
        official_game_table = $official
        official_game_table_exists = [bool]$officialExists
        space_station_dir = $spaceDir
        fx_port = $fxPort
    }
}

function Invoke-ApexExternalProcess {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [AllowNull()][string[]]$Arguments = @(),
        [int]$TimeoutMs = 8000
    )
    if ([string]::IsNullOrWhiteSpace($FilePath) -or -not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        return [pscustomobject]@{ ran = $false; timed_out = $false; exit_code = $null; stdout = ''; stderr = ''; error = "Executable not found: $FilePath" }
    }
    $p = $null
    $started = $false
    try {
        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $FilePath
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        foreach ($arg in @($Arguments)) {
            $psi.ArgumentList.Add([string]$arg)
        }
        $p = [System.Diagnostics.Process]::new()
        $p.StartInfo = $psi
        [void]$p.Start()
        $started = $true
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        $exited = $p.WaitForExit($TimeoutMs)
        if (-not $exited) {
            try { $p.Kill($true) } catch { try { $p.Kill() } catch {} }
            try { [void]$p.WaitForExit(2000) } catch {}
        }
        $stdout = ''
        $stderr = ''
        try { $stdout = $outTask.GetAwaiter().GetResult() } catch {}
        try { $stderr = $errTask.GetAwaiter().GetResult() } catch {}
        if (-not $exited) {
            return [pscustomobject]@{ ran = $true; timed_out = $true; exit_code = $null; stdout = $stdout; stderr = $stderr; error = "Timed out after $TimeoutMs ms" }
        }
        $code = $null
        try { $p.WaitForExit(); $code = $p.ExitCode } catch {}
        return [pscustomobject]@{ ran = $true; timed_out = $false; exit_code = $code; stdout = $stdout; stderr = $stderr; error = $null }
    } catch {
        return [pscustomobject]@{ ran = $started; timed_out = $false; exit_code = $null; stdout = ''; stderr = ''; error = $_.Exception.Message }
    } finally {
        if ($null -ne $p) {
            try { $p.Dispose() } catch {}
        }
    }
}

function Get-ApexProcessSnapshot {
    $list = [System.Collections.Generic.List[object]]::new()
    try {
        $procs = @(Get-CimInstance Win32_Process -ErrorAction Stop)
    } catch {
        return [pscustomobject]@{ available = $false; error = $_.Exception.Message; all = @() }
    }
    foreach ($p in $procs) {
        if ($null -eq $p) { continue }
        $name = ''
        $path = ''
        $cmd = ''
        $procId = 0
        try { $name = [string]$p.Name } catch { $name = '' }
        try { $path = [string]$p.ExecutablePath } catch { $path = '' }
        try { $cmd = [string]$p.CommandLine } catch { $cmd = '' }
        try { $procId = [int]$p.ProcessId } catch { $procId = 0 }
        $list.Add([pscustomobject]@{ pid = $procId; name = $name; path = $path; command_line = $cmd })
    }
    return [pscustomobject]@{ available = $true; error = $null; all = @($list.ToArray()) }
}

function Get-ApexPnpSnapshot {
    $list = [System.Collections.Generic.List[object]]::new()
    try {
        $devs = @(Get-PnpDevice -PresentOnly -ErrorAction Stop)
    } catch {
        return [pscustomobject]@{ available = $false; error = $_.Exception.Message; devices = @() }
    }
    foreach ($d in $devs) {
        if ($null -eq $d) { continue }
        $iid = ''
        $status = ''
        $class = ''
        $friendly = ''
        try { $iid = [string]$d.InstanceId } catch { $iid = '' }
        try { $status = [string]$d.Status } catch { $status = '' }
        try { $class = [string]$d.Class } catch { $class = '' }
        try { $friendly = [string]$d.FriendlyName } catch { $friendly = '' }
        $hw = ''
        try {
            $h = $d.HardwareID
            if ($null -ne $h) { $hw = (@($h) -join ',') }
        } catch { $hw = '' }
        $list.Add([pscustomobject]@{ instance_id = $iid; hardware_ids = $hw; status = $status; class = $class; friendly_name = $friendly })
    }
    return [pscustomobject]@{ available = $true; error = $null; devices = @($list.ToArray()) }
}

function ConvertTo-ApexHidHideEntries {
    param([AllowNull()][string]$Text)
    $out = [System.Collections.Generic.List[string]]::new()
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    foreach ($line in ($Text -split "`r?`n")) {
        $t = $line.Trim()
        if (-not $t) { continue }
        $val = ''
        if ($t -match '"([^"]+)"') {
            $val = $Matches[1]
        } else {
            $val = ($t -replace '^--[a-zA-Z-]+\s*', '').Trim().Trim('"')
        }
        if (-not [string]::IsNullOrWhiteSpace($val)) { $out.Add($val) }
    }
    return @($out | Select-Object -Unique)
}

function Get-ApexHidHideState {
    param([AllowNull()][string]$CliPath)
    $errors = [System.Collections.Generic.List[string]]::new()
    $cloakRaw = $null
    $cloakOn = $null
    $invRaw = $null
    $invOn = $null
    $hidden = @()
    $apps = @()
    if ([string]::IsNullOrWhiteSpace($CliPath) -or -not (Test-Path -LiteralPath $CliPath -PathType Leaf)) {
        $errors.Add("HidHideCLI not found: $CliPath")
        return [pscustomobject]@{
            available = $false
            cli_path = $CliPath
            cloak_state_raw = $null
            cloak_on = $null
            inv_state_raw = $null
            inverse_on = $null
            hidden_devices = @()
            hidden_apex5_entries = @()
            apps = @()
            errors = @($errors.ToArray())
        }
    }
    $rCloak = Invoke-ApexExternalProcess -FilePath $CliPath -Arguments @('--cloak-state') -TimeoutMs 5000
    if (-not $rCloak.ran -or $rCloak.timed_out -or $null -eq $rCloak.exit_code) {
        $errors.Add("HidHideCLI --cloak-state failed: $($rCloak.error)")
    } else {
        if ($rCloak.exit_code -ne 0) { $errors.Add("HidHideCLI --cloak-state exit=$($rCloak.exit_code)") }
        $cloakRaw = ([string]$rCloak.stdout).Trim()
        if ($cloakRaw -match '(?m)^\s*--cloak-on\b') { $cloakOn = $true }
        elseif ($cloakRaw -match '(?m)^\s*--cloak-off\b') { $cloakOn = $false }
    }
    $rInv = Invoke-ApexExternalProcess -FilePath $CliPath -Arguments @('--inv-state') -TimeoutMs 5000
    if (-not $rInv.ran -or $rInv.timed_out -or $null -eq $rInv.exit_code) {
        $errors.Add("HidHideCLI --inv-state failed: $($rInv.error)")
    } else {
        if ($rInv.exit_code -ne 0) { $errors.Add("HidHideCLI --inv-state exit=$($rInv.exit_code)") }
        $invRaw = ([string]$rInv.stdout).Trim()
        if ($invRaw -match '(?m)^\s*--inv-on\b') { $invOn = $true }
        elseif ($invRaw -match '(?m)^\s*--inv-off\b') { $invOn = $false }
    }
    $rDev = Invoke-ApexExternalProcess -FilePath $CliPath -Arguments @('--dev-list') -TimeoutMs 5000
    if (-not $rDev.ran -or $rDev.timed_out -or $null -eq $rDev.exit_code) {
        $errors.Add("HidHideCLI --dev-list failed: $($rDev.error)")
    } else {
        if ($rDev.exit_code -ne 0) { $errors.Add("HidHideCLI --dev-list exit=$($rDev.exit_code)") }
        $hidden = @(ConvertTo-ApexHidHideEntries -Text ([string]$rDev.stdout))
    }
    $rApp = Invoke-ApexExternalProcess -FilePath $CliPath -Arguments @('--app-list') -TimeoutMs 5000
    if (-not $rApp.ran -or $rApp.timed_out -or $null -eq $rApp.exit_code) {
        $errors.Add("HidHideCLI --app-list failed: $($rApp.error)")
    } else {
        if ($rApp.exit_code -ne 0) { $errors.Add("HidHideCLI --app-list exit=$($rApp.exit_code)") }
        $apps = @(ConvertTo-ApexHidHideEntries -Text ([string]$rApp.stdout))
    }
    $hiddenApex = @($hidden | Where-Object { [string]$_ -match 'VID_37D7&PID_2501' })
    return [pscustomobject]@{
        available = $true
        cli_path = $CliPath
        cloak_state_raw = $cloakRaw
        cloak_on = $cloakOn
        inv_state_raw = $invRaw
        inverse_on = $invOn
        hidden_devices = @($hidden)
        hidden_apex5_entries = @($hiddenApex)
        apps = @($apps)
        errors = @($errors.ToArray())
    }
}

function Get-ApexTcpListenersOnPort {
    param([Parameter(Mandatory)][int]$Port)
    try {
        $all = @(Get-NetTCPConnection -State Listen -ErrorAction Stop)
    } catch {
        $msg = $_.Exception.Message
        if ($msg -match 'No MSFT_NetTCPConnection') {
            return [pscustomobject]@{ available = $true; error = $null; listeners = @() }
        }
        return [pscustomobject]@{ available = $false; error = $msg; listeners = @() }
    }
    $out = [System.Collections.Generic.List[object]]::new()
    foreach ($c in $all) {
        if ($null -eq $c) { continue }
        $lp = 0
        try { $lp = [int]$c.LocalPort } catch { continue }
        if ($lp -ne $Port) { continue }
        $pidVal = 0
        try { $pidVal = [int]$c.OwningProcess } catch { $pidVal = 0 }
        $out.Add([pscustomobject]@{
            local_address = [string]$c.LocalAddress
            local_port = $lp
            state = [string]$c.State
            pid = $pidVal
            process_name = ''
        })
    }
    return [pscustomobject]@{ available = $true; error = $null; listeners = @($out.ToArray()) }
}

function Read-ApexMockPreflight {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Mock state file not found: $Path"
    }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { throw "Mock state file is empty: $Path" }
    try {
        $obj = $raw | ConvertFrom-Json -ErrorAction Stop
    } catch {
        throw "Mock state JSON parse failed: $($_.Exception.Message)"
    }
    $required = @('admin', 'asb', 'virtual_devices', 'physical_apex5', 'official', 'hidhide', 'fx', 'game')
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($name in $required) {
        if ($null -eq (Get-ApexProp $obj $name $null)) { $missing.Add($name) }
    }
    if ($missing.Count -gt 0) {
        throw ("Mock state missing required sections: " + ($missing -join ', '))
    }
    if ($null -eq (Get-ApexProp $obj 'schema_version' $null)) { $obj | Add-Member -NotePropertyName schema_version -NotePropertyValue 1 -Force }
    if ($null -eq (Get-ApexProp $obj 'mode' $null)) { $obj | Add-Member -NotePropertyName mode -NotePropertyValue 'mock' -Force }
    return $obj
}

function Get-ApexPreflight {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [AllowNull()][object]$RoutesTable = $null,
        [string]$GamePath = '',
        [string]$MockStatePath = ''
    )
    if (-not [string]::IsNullOrWhiteSpace($MockStatePath)) {
        return Read-ApexMockPreflight -Path $MockStatePath
    }

    $errors = [System.Collections.Generic.List[string]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()

    $isAdmin = Test-ApexIsAdmin
    $admin = [pscustomobject]@{ is_admin = [bool]$isAdmin }

    $paths = Get-ApexPaths -Root $Root -RoutesTable $RoutesTable
    $gameExeName = Get-ApexExeName $GamePath

    $procSnap = Get-ApexProcessSnapshot
    $rawProcs = @()
    if (-not $procSnap.available) {
        $errors.Add("Process enumeration failed: $($procSnap.error)")
    } else {
        $rawProcs = @($procSnap.all)
    }
    $procNameByPid = @{}
    foreach ($p in $rawProcs) {
        if ($p.pid -gt 0) { $procNameByPid[[int]$p.pid] = [string]$p.name }
    }

    # ASB / ApexSenseBridge / viiper processes
    $asbList = [System.Collections.Generic.List[object]]::new()
    $asbRoles = @{ tray = 0; engine = 0; control = 0; viiper = 0; updater = 0; other = 0 }
    foreach ($p in $rawProcs) {
        $name = [string]$p.name
        if ($name -notmatch '(?i)^(ApexSenseBridge.*\.exe|viiper\.exe)$') { continue }
        $role = 'other'
        switch -Regex ($name) {
            '(?i)^ApexSenseBridgeTray\.exe$' { $role = 'tray'; break }
            '(?i)^ApexSenseBridge\.exe$' { $role = 'engine'; break }
            '(?i)^ApexSenseBridgeControl\.exe$' { $role = 'control'; break }
            '(?i)^ApexSenseBridgeUpdater\.exe$' { $role = 'updater'; break }
            '(?i)^viiper\.exe$' { $role = 'viiper'; break }
            default { $role = 'other' }
        }
        $asbRoles[$role] = [int]$asbRoles[$role] + 1
        $asbList.Add([pscustomobject]@{ name = $name; pid = [int]$p.pid; role = $role; path = [string]$p.path })
    }
    $asb = [pscustomobject]@{
        processes = @($asbList.ToArray())
        bridge_active = ([bool]($asbRoles.tray -gt 0 -or $asbRoles.engine -gt 0 -or $asbRoles.viiper -gt 0))
        tray_running = ([bool]($asbRoles.tray -gt 0))
        engine_running = ([bool]($asbRoles.engine -gt 0))
        control_running = ([bool]($asbRoles.control -gt 0))
        viiper_running = ([bool]($asbRoles.viiper -gt 0))
        updater_running = ([bool]($asbRoles.updater -gt 0))
        other_running = ([bool]($asbRoles.other -gt 0))
        any_related = ([bool]($asbList.Count -gt 0))
    }

    # PnP devices
    $pnpSnap = Get-ApexPnpSnapshot
    $pnpDevices = @()
    if (-not $pnpSnap.available) {
        $errors.Add("PnP device enumeration failed: $($pnpSnap.error)")
    } else {
        $pnpDevices = @($pnpSnap.devices)
    }
    $selectPnp = {
        param([string]$Pattern)
        @($pnpDevices | Where-Object {
            ([string]$_.instance_id -match $Pattern) -or ([string]$_.hardware_ids -match $Pattern)
        } | ForEach-Object {
            [pscustomobject]@{ instance_id = [string]$_.instance_id; status = [string]$_.status; class = [string]$_.class; friendly_name = [string]$_.friendly_name }
        })
    }
    $devDualSense = @(& $selectPnp 'VID_054C&PID_0CE6')
    $devApex6 = @(& $selectPnp 'VID_37D7&PID_2502')
    $devApex5 = @(& $selectPnp 'VID_37D7&PID_2501')
    $virtualDevices = [pscustomobject]@{
        dualsense_054c_0ce6 = [pscustomobject]@{ present = ([bool]($devDualSense.Count -gt 0)); count = $devDualSense.Count; devices = @($devDualSense) }
        apex6_37d7_2502 = [pscustomobject]@{ present = ([bool]($devApex6.Count -gt 0)); count = $devApex6.Count; devices = @($devApex6) }
    }
    $physicalApex5 = [pscustomobject]@{
        present = ([bool]($devApex5.Count -gt 0))
        visible = ([bool]($devApex5.Count -gt 0))
        count = $devApex5.Count
        devices = @($devApex5)
        note = 'Based on Get-PnpDevice -PresentOnly; HidHide cloaking is reported under hidhide.'
    }

    # Official Space Station service and processes
    $svcOut = [pscustomobject]@{ name = 'Flydigi Space Station Service'; found = $false; state = $null; start_mode = $null; pid = $null; error = $null }
    try {
        $svc = Get-CimInstance Win32_Service -Filter "Name='Flydigi Space Station Service'" -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $svc) {
            $svcOut = [pscustomobject]@{
                name = [string]$svc.Name
                found = $true
                state = [string]$svc.State
                start_mode = [string]$svc.StartMode
                pid = [int]$svc.ProcessId
                error = $null
            }
        }
    } catch {
        $svcOut.error = $_.Exception.Message
        $errors.Add("Service query failed: $($_.Exception.Message)")
    }
    $officialProcs = [System.Collections.Generic.List[object]]::new()
    $uiProcs = [System.Collections.Generic.List[object]]::new()
    $serviceProcCount = 0
    foreach ($p in $rawProcs) {
        $name = [string]$p.name
        if ($name -notmatch '(?i)^(SpaceStationService\.exe|Flydigi Space Station\.exe|Space Station UI\.exe)$') { continue }
        $role = 'other'
        if ($name -ieq 'SpaceStationService.exe') { $role = 'service'; $serviceProcCount++ }
        elseif ($name -match '(?i)^(Flydigi Space Station\.exe|Space Station UI\.exe)$') { $role = 'ui' }
        $rec = [pscustomobject]@{ name = $name; pid = [int]$p.pid; role = $role; path = [string]$p.path }
        $officialProcs.Add($rec)
        if ($role -eq 'ui') { $uiProcs.Add($rec) }
    }
    $official = [pscustomobject]@{
        service = $svcOut
        service_process_running = ([bool]($serviceProcCount -gt 0))
        ui_process_running = ([bool]($uiProcs.Count -gt 0))
        processes = @($officialProcs.ToArray())
        ui_processes = @($uiProcs.ToArray())
    }

    # fx chain and xHaptics Engine
    $fxList = [System.Collections.Generic.List[object]]::new()
    $xhList = [System.Collections.Generic.List[object]]::new()
    $fxCmdPattern = '(?i)(usbip_apex6|tcp_proxy2|k5_writer|watchdog\.py|auto_keepalive|hotplug|vibe_monitor|play_test_tone|run_live_test|reload_chain|repos[\\/]fx[\\/])'
    $fxPathPattern = '(?i)[\\/]repos[\\/]fx[\\/]'
    foreach ($p in $rawProcs) {
        $name = [string]$p.name
        $path = [string]$p.path
        $cmd = [string]$p.command_line
        if ($name -match '(?i)^xHaptics.*\.exe$') {
            $xhList.Add([pscustomobject]@{ name = $name; pid = [int]$p.pid; path = $path })
            continue
        }
        $isFx = $false
        $why = ''
        if ($name -match '(?i)^(python|pythonw)\.exe$' -and $cmd -match $fxCmdPattern) {
            $isFx = $true
            $why = 'python-commandline'
        } elseif ($path -match $fxPathPattern) {
            $isFx = $true
            $why = 'fx-repo-path'
        } elseif ($name -match '(?i)^(k5_writer|app|server)\.exe$' -and ($path -match $fxPathPattern -or $cmd -match $fxCmdPattern)) {
            $isFx = $true
            $why = 'fx-helper'
        }
        if ($isFx) {
            $fxList.Add([pscustomobject]@{ name = $name; pid = [int]$p.pid; path = $path; matched_by = $why })
        }
    }
    $tcp = Get-ApexTcpListenersOnPort -Port ([int]$paths.fx_port)
    $listeners = [System.Collections.Generic.List[object]]::new()
    if (-not $tcp.available) {
        $errors.Add("Port $($paths.fx_port) query failed: $($tcp.error)")
    } else {
        foreach ($l in @($tcp.listeners)) {
            $ownerName = ''
            if ($procNameByPid.ContainsKey([int]$l.pid)) { $ownerName = [string]$procNameByPid[[int]$l.pid] }
            $listeners.Add([pscustomobject]@{ local_address = $l.local_address; local_port = $l.local_port; state = $l.state; pid = $l.pid; process_name = $ownerName })
        }
    }
    $fx = [pscustomobject]@{
        processes = @($fxList.ToArray())
        count = $fxList.Count
        port_3241_listening = ([bool]($listeners.Count -gt 0))
        listeners = @($listeners.ToArray())
        xhaptics_processes = @($xhList.ToArray())
        xhaptics_running = ([bool]($xhList.Count -gt 0))
    }

    # HidHide read-only state
    $hidhide = Get-ApexHidHideState -CliPath $paths.hidhide_cli
    foreach ($he in @(Get-ApexProp $hidhide 'errors' @())) {
        if (-not [string]::IsNullOrWhiteSpace([string]$he)) { $warnings.Add("HidHide: $he") }
    }

    # Game process resolution
    $monitorList = @(Get-ApexMonitorExecutables -RoutesTable $RoutesTable)
    $explicitMatches = [System.Collections.Generic.List[object]]::new()
    $configuredMatches = [System.Collections.Generic.List[object]]::new()
    $matchedRoute = $null
    if (-not [string]::IsNullOrWhiteSpace($GamePath)) {
        $matchedRoute = Resolve-ApexRoute -RoutesTable $RoutesTable -Executable $GamePath
        foreach ($p in $rawProcs) {
            if (Test-ApexExeMatches -Left ([string]$p.name) -Right $GamePath) {
                $explicitMatches.Add([pscustomobject]@{ name = [string]$p.name; pid = [int]$p.pid; path = [string]$p.path })
            }
        }
    }
    $configuredPids = [System.Collections.Generic.HashSet[int]]::new()
    if ($monitorList.Count -gt 0) {
        foreach ($p in $rawProcs) {
            $matchedExe = $null
            foreach ($m in $monitorList) {
                if (Test-ApexExeMatches -Left ([string]$p.name) -Right ([string]$m)) {
                    $matchedExe = [string]$m
                    break
                }
            }
            if ($null -ne $matchedExe -and $configuredPids.Add([int]$p.pid)) {
                $configuredMatches.Add([pscustomobject]@{ executable = $matchedExe; name = [string]$p.name; pid = [int]$p.pid; path = [string]$p.path })
            }
        }
    }
    $gameChecked = (-not [string]::IsNullOrWhiteSpace($GamePath)) -or ($monitorList.Count -gt 0)
    $explicitRunning = ($explicitMatches.Count -gt 0)
    $configuredRunning = ($configuredMatches.Count -gt 0)
    $game = [pscustomobject]@{
        checked = [bool]$gameChecked
        query = if (-not [string]::IsNullOrWhiteSpace($GamePath)) { $gameExeName } else { $null }
        exe = if (-not [string]::IsNullOrWhiteSpace($GamePath)) { $gameExeName } else { $null }
        running = [bool]($explicitRunning -or $configuredRunning)
        explicit_running = [bool]$explicitRunning
        configured_running = [bool]$configuredRunning
        processes = @($explicitMatches.ToArray())
        configured_matches = @($configuredMatches.ToArray())
        matched_route = $matchedRoute
    }

    $state = [pscustomobject]@{
        schema_version = 1
        generated_at = (Get-Date).ToString('o')
        mode = 'live'
        admin = $admin
        asb = $asb
        virtual_devices = $virtualDevices
        physical_apex5 = $physicalApex5
        official = $official
        hidhide = $hidhide
        fx = $fx
        game = $game
        errors = @($errors.ToArray())
        warnings = @($warnings.ToArray())
    }
    return $state
}

function Format-ApexScalar {
    param([AllowNull()][object]$Value)
    if ($null -eq $Value) { return '-' }
    if ($Value -is [string] -and [string]::IsNullOrWhiteSpace($Value)) { return '-' }
    return [string]$Value
}

function Format-ApexPreflightSummary {
    param([AllowNull()][object]$State)
    $lines = [System.Collections.Generic.List[string]]::new()
    if ($null -eq $State) {
        $lines.Add('PREFLIGHT: unavailable')
        return @($lines.ToArray())
    }
    $admin = Get-ApexProp $State 'admin' $null
    $lines.Add(("ADMIN: is_admin={0}" -f (Format-ApexScalar (Get-ApexProp $admin 'is_admin' $false))))

    $asb = Get-ApexProp $State 'asb' $null
    $asbProcs = @(Get-ApexProp $asb 'processes' @())
    $lines.Add(("ASB: bridge_active={0} tray={1} engine={2} control={3} viiper={4} related={5}" -f (Format-ApexScalar (Get-ApexProp $asb 'bridge_active' $false)), (Format-ApexScalar (Get-ApexProp $asb 'tray_running' $false)), (Format-ApexScalar (Get-ApexProp $asb 'engine_running' $false)), (Format-ApexScalar (Get-ApexProp $asb 'control_running' $false)), (Format-ApexScalar (Get-ApexProp $asb 'viiper_running' $false)), $asbProcs.Count))

    $vd = Get-ApexProp $State 'virtual_devices' $null
    $ds = Get-ApexProp $vd 'dualsense_054c_0ce6' $null
    $v6 = Get-ApexProp $vd 'apex6_37d7_2502' $null
    $lines.Add(("VIRTUAL_DUALSENSE_054C_0CE6: present={0} count={1}" -f (Format-ApexScalar (Get-ApexProp $ds 'present' $false)), (Format-ApexScalar (Get-ApexProp $ds 'count' 0))))
    $lines.Add(("VIRTUAL_APEX6_37D7_2502: present={0} count={1}" -f (Format-ApexScalar (Get-ApexProp $v6 'present' $false)), (Format-ApexScalar (Get-ApexProp $v6 'count' 0))))

    $phys = Get-ApexProp $State 'physical_apex5' $null
    $lines.Add(("PHYSICAL_APEX5_37D7_2501: present={0} visible={1} count={2}" -f (Format-ApexScalar (Get-ApexProp $phys 'present' $false)), (Format-ApexScalar (Get-ApexProp $phys 'visible' $false)), (Format-ApexScalar (Get-ApexProp $phys 'count' 0))))

    $official = Get-ApexProp $State 'official' $null
    $svc = Get-ApexProp $official 'service' $null
    $lines.Add(("SPACE_STATION_SERVICE: found={0} state={1} start_mode={2} pid={3}" -f (Format-ApexScalar (Get-ApexProp $svc 'found' $false)), (Format-ApexScalar (Get-ApexProp $svc 'state' $null)), (Format-ApexScalar (Get-ApexProp $svc 'start_mode' $null)), (Format-ApexScalar (Get-ApexProp $svc 'pid' $null))))
    $uiProcs = @(Get-ApexProp $official 'ui_processes' @())
    $lines.Add(("SPACE_STATION_UI: running={0} ui_processes={1} service_process_running={2}" -f (Format-ApexScalar (Get-ApexProp $official 'ui_process_running' $false)), $uiProcs.Count, (Format-ApexScalar (Get-ApexProp $official 'service_process_running' $false))))

    $hid = Get-ApexProp $State 'hidhide' $null
    $cloakOn = Get-ApexProp $hid 'cloak_on' $null
    $cloakText = 'unknown'
    if ($null -ne $cloakOn) {
        if ([bool]$cloakOn) { $cloakText = 'on' } else { $cloakText = 'off' }
    }
    $invOn = Get-ApexProp $hid 'inverse_on' $null
    $invText = 'unknown'
    if ($null -ne $invOn) {
        if ([bool]$invOn) { $invText = 'on' } else { $invText = 'off' }
    }
    $hiddenDevices = @(Get-ApexProp $hid 'hidden_devices' @())
    $apexHidden = @(Get-ApexProp $hid 'hidden_apex5_entries' @())
    if ($apexHidden.Count -eq 0 -and $hiddenDevices.Count -gt 0) {
        $apexHidden = @($hiddenDevices | Where-Object { [string]$_ -match 'VID_37D7&PID_2501' })
    }
    $apps = @(Get-ApexProp $hid 'apps' @())
    $lines.Add(("HIDHIDE: available={0} cloak={1} inverse={2} hidden={3} apex5_hidden={4} apps={5}" -f (Format-ApexScalar (Get-ApexProp $hid 'available' $false)), $cloakText, $invText, $hiddenDevices.Count, $apexHidden.Count, $apps.Count))
    foreach ($he in @(Get-ApexProp $hid 'errors' @())) {
        if (-not [string]::IsNullOrWhiteSpace([string]$he)) { $lines.Add("HIDHIDE_ERROR: " + [string]$he) }
    }

    $fx = Get-ApexProp $State 'fx' $null
    $fxProcs = @(Get-ApexProp $fx 'processes' @())
    $lines.Add(("FX: processes={0} port_3241_listening={1} xhaptics_running={2}" -f $fxProcs.Count, (Format-ApexScalar (Get-ApexProp $fx 'port_3241_listening' $false)), (Format-ApexScalar (Get-ApexProp $fx 'xhaptics_running' $false))))

    $game = Get-ApexProp $State 'game' $null
    $lines.Add(("GAME: checked={0} query={1} running={2} explicit={3} configured={4}" -f (Format-ApexScalar (Get-ApexProp $game 'checked' $false)), (Format-ApexScalar (Get-ApexProp $game 'query' $null)), (Format-ApexScalar (Get-ApexProp $game 'running' $false)), (Format-ApexScalar (Get-ApexProp $game 'explicit_running' $false)), (Format-ApexScalar (Get-ApexProp $game 'configured_running' $false))))
    $mr = Get-ApexProp $game 'matched_route' $null
    if ($null -ne $mr) { $lines.Add((Format-ApexRouteLine $mr)) }

    foreach ($w in @(Get-ApexProp $State 'warnings' @())) {
        if (-not [string]::IsNullOrWhiteSpace([string]$w)) { $lines.Add("WARNING: " + [string]$w) }
    }
    foreach ($e in @(Get-ApexProp $State 'errors' @())) {
        if (-not [string]::IsNullOrWhiteSpace([string]$e)) { $lines.Add("ERROR: " + [string]$e) }
    }
    return @($lines.ToArray())
}

function Get-ApexServiceStatusLine {
    param([AllowNull()][object]$State)
    $official = Get-ApexProp $State 'official' $null
    $svc = Get-ApexProp $official 'service' $null
    return ("SERVICE: name='{0}' found={1} state={2} start_mode={3} pid={4} service_process_running={5} ui_process_running={6}" -f (Format-ApexScalar (Get-ApexProp $svc 'name' 'Flydigi Space Station Service')), (Format-ApexScalar (Get-ApexProp $svc 'found' $false)), (Format-ApexScalar (Get-ApexProp $svc 'state' $null)), (Format-ApexScalar (Get-ApexProp $svc 'start_mode' $null)), (Format-ApexScalar (Get-ApexProp $svc 'pid' $null)), (Format-ApexScalar (Get-ApexProp $official 'service_process_running' $false)), (Format-ApexScalar (Get-ApexProp $official 'ui_process_running' $false)))
}

# ---------------------------------------------------------------------------
# ASB Tray settings helpers (audio assist).
# The Tray reads its settings once at startup from
# %LOCALAPPDATA%\ApexSenseBridge\tray_settings.json and silently falls back to
# all defaults when the JSON is bad. These helpers therefore validate before
# writing, keep every field except AudioAssist, and verify the result.
# ---------------------------------------------------------------------------

function Test-ApexTrayProcessRunning {
    # Returns $true/$false, or $null when the process list cannot be read.
    $snap = Get-ApexProcessSnapshot
    if (-not $snap.available) { return $null }
    foreach ($p in @($snap.all)) {
        if ([string]$p.name -ieq 'ApexSenseBridgeTray.exe') { return $true }
    }
    return $false
}

function Get-ApexDefaultTraySettingsPath {
    try {
        $local = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    } catch {
        $local = ''
    }
    if ([string]::IsNullOrWhiteSpace($local)) { return '' }
    return (Join-Path (Join-Path $local 'ApexSenseBridge') 'tray_settings.json')
}

function Get-ApexBytesSha256 {
    param([Parameter(Mandatory)][byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($Bytes)
        return ([System.Convert]::ToHexString($hash)).ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Read-ApexJsonText {
    param([Parameter(Mandatory)][string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
    return $text
}

function Get-ApexJsonKeysIgnoringCase {
    param(
        [AllowNull()][object]$Object,
        [Parameter(Mandatory)][string]$Name
    )
    $keys = [System.Collections.Generic.List[string]]::new()
    if ($Object -isnot [System.Text.Json.Nodes.JsonObject]) { return @() }
    foreach ($kv in $Object) {
        if ([string]$kv.Key -ieq $Name) { $keys.Add([string]$kv.Key) }
    }
    return @($keys.ToArray())
}

function Read-ApexJsonBool {
    param([AllowNull()][object]$Node)
    if ($null -eq $Node) { return [pscustomobject]@{ ok = $false; value = $null; error = 'value is null' } }
    $kind = ''
    try { $kind = $Node.GetValueKind().ToString() } catch {
        return [pscustomobject]@{ ok = $false; value = $null; error = 'value is not a JSON scalar' }
    }
    if ($kind -eq 'True') { return [pscustomobject]@{ ok = $true; value = $true; error = $null } }
    if ($kind -eq 'False') { return [pscustomobject]@{ ok = $true; value = $false; error = $null } }
    return [pscustomobject]@{ ok = $false; value = $null; error = ("value is " + $kind) }
}

function Get-ApexTrayAudioAssistField {
    # Resolves AudioAssist without depending on the file's key casing. The Tray
    # serializer writes "AudioAssist", but older/custom files may spell it
    # differently and must not pass the read check and then fail the write check.
    param([AllowNull()][object]$Root)
    if ($Root -isnot [System.Text.Json.Nodes.JsonObject]) {
        return [pscustomobject]@{ ok = $false; present = $false; value = $false; key = $null; error = 'Settings JSON root is not an object.' }
    }
    $keys = @(Get-ApexJsonKeysIgnoringCase -Object $Root -Name 'AudioAssist')
    if ($keys.Count -gt 1) {
        return [pscustomobject]@{ ok = $false; present = $true; value = $false; key = $null; error = 'Settings JSON has duplicate AudioAssist fields (case variants).' }
    }
    if ($keys.Count -eq 0) {
        return [pscustomobject]@{ ok = $true; present = $false; value = $false; key = $null; error = $null }
    }
    $bool = Read-ApexJsonBool -Node $Root[$keys[0]]
    if (-not $bool.ok) {
        return [pscustomobject]@{ ok = $false; present = $true; value = $false; key = $keys[0]; error = 'AudioAssist is not a boolean: ' + $bool.error + '.' }
    }
    return [pscustomobject]@{ ok = $true; present = $true; value = [bool]$bool.value; key = $keys[0]; error = $null }
}

function Get-ApexTraySettingsInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Path)
    $info = [pscustomobject]@{
        path = $Path
        exists = $false
        valid = $false
        audio_assist = $false
        effective_apex5_rumble = $true
        effective_apex5_rumble_source = 'default'
        raw_sha256 = $null
        size = 0
        error = $null
    }
    if ([string]::IsNullOrWhiteSpace($Path)) {
        $info.error = 'Settings path is empty.'
        return $info
    }
    $exists = $false
    try {
        $exists = Test-Path -LiteralPath $Path -PathType Leaf
    } catch {
        $info.error = 'Settings path cannot be inspected: ' + $_.Exception.Message
        return $info
    }
    if (-not $exists) {
        # A missing file is a normal state: Tray would use its defaults.
        $info.valid = $true
        return $info
    }
    $info.exists = $true
    $bytes = $null
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
    } catch {
        $info.error = 'Settings file cannot be read: ' + $_.Exception.Message
        return $info
    }
    $info.size = $bytes.Length
    try {
        $info.raw_sha256 = Get-ApexBytesSha256 -Bytes $bytes
    } catch {
        $info.error = 'SHA-256 could not be computed: ' + $_.Exception.Message
        return $info
    }
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
    $root = $null
    try {
        $root = [System.Text.Json.Nodes.JsonNode]::Parse($text)
    } catch {
        $info.error = 'Settings JSON does not parse: ' + $_.Exception.Message
        return $info
    }
    if ($root -isnot [System.Text.Json.Nodes.JsonObject]) {
        $info.error = 'Settings JSON root is not an object.'
        return $info
    }

    $assistField = Get-ApexTrayAudioAssistField -Root $root
    if (-not $assistField.ok) {
        $info.error = $assistField.error
        return $info
    }
    $info.audio_assist = [bool]$assistField.value

    # Effective Apex 5 rumble mirrors TraySettings.GetControllerCalibration:
    # - apex5 entry missing or null: migrate the top-level EnableRumble (default true).
    # - apex5 entry is a JSON object: the object wins, and a missing EnableRumble
    #   key inside it keeps ControllerCalibration's property default (true); the
    #   top-level value is only used when apex5 itself is absent/null.
    $topRumble = $true
    $topPresent = $false
    $topKeys = @(Get-ApexJsonKeysIgnoringCase -Object $root -Name 'EnableRumble')
    if ($topKeys.Count -gt 1) {
        $info.error = 'Settings JSON has duplicate EnableRumble fields (case variants).'
        return $info
    }
    if ($topKeys.Count -eq 1) {
        $bool = Read-ApexJsonBool -Node $root[$topKeys[0]]
        if (-not $bool.ok) {
            $info.error = 'EnableRumble is not a boolean: ' + $bool.error + '.'
            return $info
        }
        $topRumble = [bool]$bool.value
        $topPresent = $true
    }
    $calKeys = @(Get-ApexJsonKeysIgnoringCase -Object $root -Name 'ControllerCalibrations')
    if ($calKeys.Count -gt 1) {
        $info.error = 'Settings JSON has duplicate ControllerCalibrations fields (case variants).'
        return $info
    }
    $effective = $topRumble
    $effectiveSource = if ($topPresent) { 'top-level' } else { 'default' }
    if ($calKeys.Count -eq 1) {
        $calNode = $root[$calKeys[0]]
        if ($null -ne $calNode) {
            if ($calNode -isnot [System.Text.Json.Nodes.JsonObject]) {
                $info.error = 'ControllerCalibrations is not a JSON object.'
                return $info
            }
            $apex5Key = $null
            foreach ($kv in $calNode) {
                if ([string]$kv.Key -ceq 'apex5') { $apex5Key = [string]$kv.Key; break }
            }
            if ($null -ne $apex5Key) {
                $apexNode = $calNode[$apex5Key]
                # Tray treats a missing or null apex5 entry as "migrate from
                # the top-level fields", so a null value falls back too.
                if ($null -ne $apexNode) {
                    if ($apexNode -isnot [System.Text.Json.Nodes.JsonObject]) {
                        $info.error = 'ControllerCalibrations.apex5 is not a JSON object.'
                        return $info
                    }
                    $rumbleKeys = @(Get-ApexJsonKeysIgnoringCase -Object $apexNode -Name 'EnableRumble')
                    if ($rumbleKeys.Count -gt 1) {
                        $info.error = 'ControllerCalibrations.apex5 has duplicate EnableRumble fields (case variants).'
                        return $info
                    }
                    if ($rumbleKeys.Count -eq 1) {
                        $bool = Read-ApexJsonBool -Node $apexNode[$rumbleKeys[0]]
                        if (-not $bool.ok) {
                            $info.error = 'ControllerCalibrations.apex5.EnableRumble is not a boolean: ' + $bool.error + '.'
                            return $info
                        }
                        $effective = [bool]$bool.value
                        $effectiveSource = 'apex5'
                    } else {
                        # Object present without EnableRumble: ControllerCalibration
                        # constructor default is true; do not migrate top-level here.
                        $effective = $true
                        $effectiveSource = 'apex5-default'
                    }
                }
            }
        }
    }
    $info.effective_apex5_rumble = [bool]$effective
    $info.effective_apex5_rumble_source = $effectiveSource
    $info.valid = $true
    return $info
}

function New-ApexTraySettingsDefaultJson {
    param([bool]$AudioAssist = $true)
    $o = [System.Text.Json.Nodes.JsonObject]::new()
    $o['AutoDetectGames'] = $true
    $o['TriggerOnAdaptiveTriggers'] = $true
    $o['TriggerOnHapticFeedback'] = $true
    $o['EnableNotifications'] = $true
    $o['EnableRumble'] = $true
    $o['SyncLightbar'] = $false
    $o['ZoneEmulation'] = $true
    $o['Apex6Rate2kHz'] = $true
    $o['AudioAssist'] = $AudioAssist
    $o['HapticThresholdPercent'] = 12
    $o['TriggerStrengthPercent'] = 100
    $o['VibrationStrengthPercent'] = 100
    $o['Apex4GyroStrengthPercent'] = 100
    $o['Apex4GyroYawStrengthPercent'] = 100
    $o['GameExecutables'] = [System.Text.Json.Nodes.JsonObject]::new()
    $o['InitializationTimeoutSeconds'] = 20
    $o['Language'] = 'auto'
    $o['SendVersionStats'] = $true
    $o['InstallId'] = $null
    $o['SupportHintShown'] = $false
    $o['ExcludedGames'] = [System.Text.Json.Nodes.JsonArray]::new()
    $o['ManualFixAllowedGames'] = [System.Text.Json.Nodes.JsonArray]::new()
    $o['ApexProfileSlots'] = [System.Text.Json.Nodes.JsonObject]::new()
    $o['GameTunings'] = [System.Text.Json.Nodes.JsonObject]::new()
    $o['ControllerCalibrations'] = $null
    $o['SelectedControllerKey'] = $null
    $o['UpdateAttemptVersion'] = $null
    $o['UpdatePackageFailedVersion'] = $null
    return $o.ToJsonString()
}

function New-ApexTraySettingsAudioAssistText {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$OriginalJson)
    $root = [System.Text.Json.Nodes.JsonNode]::Parse($OriginalJson)
    if ($root -isnot [System.Text.Json.Nodes.JsonObject]) {
        throw 'Settings JSON root is not an object.'
    }
    $assistKeys = @(Get-ApexJsonKeysIgnoringCase -Object $root -Name 'AudioAssist')
    foreach ($key in $assistKeys) {
        $root[$key] = $true
    }
    if ($assistKeys.Count -eq 0) {
        $root['AudioAssist'] = $true
    }
    return $root.ToJsonString()
}

function Test-ApexTraySettingsEquivalentWithoutAudioAssist {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$ExpectedJson,
        [Parameter(Mandatory)][AllowEmptyString()][string]$ActualJson
    )
    try {
        $expected = [System.Text.Json.Nodes.JsonNode]::Parse($ExpectedJson)
        $actual = [System.Text.Json.Nodes.JsonNode]::Parse($ActualJson)
    } catch {
        return $false
    }
    if ($expected -isnot [System.Text.Json.Nodes.JsonObject]) { return $false }
    if ($actual -isnot [System.Text.Json.Nodes.JsonObject]) { return $false }
    foreach ($obj in @($expected, $actual)) {
        $toRemove = [System.Collections.Generic.List[string]]::new()
        foreach ($kv in $obj) {
            if ([string]$kv.Key -ieq 'AudioAssist') { $toRemove.Add([string]$kv.Key) }
        }
        foreach ($key in $toRemove) { [void]$obj.Remove($key) }
    }
    return [System.Text.Json.Nodes.JsonNode]::DeepEquals($expected, $actual)
}

function New-ApexTraySettingsBackupPath {
    param(
        [Parameter(Mandatory)][string]$SettingsPath,
        [AllowNull()][string]$Sha256
    )
    $dir = [System.IO.Path]::GetDirectoryName($SettingsPath)
    if ([string]::IsNullOrWhiteSpace($dir)) { $dir = '.' }
    $leaf = [System.IO.Path]::GetFileName($SettingsPath)
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmssfff')
    $suffix = 'nohash'
    if (-not [string]::IsNullOrWhiteSpace($Sha256)) {
        $suffix = if ($Sha256.Length -ge 12) { $Sha256.Substring(0, 12) } else { $Sha256 }
    }
    $base = Join-Path $dir ($leaf + '.bak.' + $stamp + '.' + $suffix)
    $candidate = $base
    $counter = 1
    while (Test-Path -LiteralPath $candidate) {
        $candidate = $base + '-' + $counter
        $counter++
    }
    return $candidate
}

function Write-ApexFileVerified {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Text
    )
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($Path, $Text, $utf8)
    $repoText = Read-ApexJsonText -Path $Path
    if ($repoText -cne $Text) {
        throw "Verification read-back does not match the generated JSON: $Path"
    }
}

function Set-ApexTrayAudioAssist {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$DryRun
    )
    $result = [pscustomobject]@{
        ok = $false
        status = 'failed'
        path = $Path
        created = $false
        sha_before = $null
        sha_after = $null
        backup_path = $null
        backup_sha256 = $null
        message = ''
        error = $null
    }
    if ([string]::IsNullOrWhiteSpace($Path)) {
        $result.error = 'Settings path is empty.'
        return $result
    }
    $info = Get-ApexTraySettingsInfo -Path $Path
    if ($info.exists) {
        $result.sha_before = $info.raw_sha256
        if (-not $info.valid) {
            $result.error = 'Existing settings file is not usable: ' + $info.error
            return $result
        }
        if ([bool]$info.audio_assist) {
            $result.ok = $true
            $result.status = 'skipped'
            $result.message = 'Audio assist is already enabled; no file was written.'
            return $result
        }
        $plannedBackup = New-ApexTraySettingsBackupPath -SettingsPath $Path -Sha256 ([string]$info.raw_sha256)
        if ($DryRun) {
            $result.ok = $true
            $result.status = 'would_update'
            $result.backup_path = $plannedBackup
            $result.message = 'DryRun: would enable audio assist and keep every other field; no file or backup is created.'
            return $result
        }

        $originalBytes = $null
        try {
            $originalBytes = [System.IO.File]::ReadAllBytes($Path)
        } catch {
            $result.error = 'Settings file could not be re-read before writing: ' + $_.Exception.Message
            return $result
        }
        $originalHash = Get-ApexBytesSha256 -Bytes $originalBytes
        if ($originalHash -ne [string]$info.raw_sha256) {
            $result.error = 'Settings file changed while preparing the update; rerun so the current file is handled.'
            return $result
        }
        $originalText = [System.Text.Encoding]::UTF8.GetString($originalBytes)
        if ($originalText.Length -gt 0 -and $originalText[0] -eq [char]0xFEFF) { $originalText = $originalText.Substring(1) }
        $newText = $null
        try {
            $newText = New-ApexTraySettingsAudioAssistText -OriginalJson $originalText
        } catch {
            $result.error = 'Updated JSON could not be built: ' + $_.Exception.Message
            return $result
        }
        if (-not (Test-ApexTraySettingsEquivalentWithoutAudioAssist -ExpectedJson $originalText -ActualJson $newText)) {
            $result.error = 'Updated JSON would change fields other than AudioAssist; aborting without writing.'
            return $result
        }
        try {
            $parsedNew = [System.Text.Json.Nodes.JsonNode]::Parse($newText)
            if ($parsedNew -isnot [System.Text.Json.Nodes.JsonObject]) { throw 'Updated JSON root is not an object.' }
            $assistField = Get-ApexTrayAudioAssistField -Root $parsedNew
            if (-not $assistField.ok) { throw ('Updated JSON validation failed: ' + $assistField.error) }
            if (-not $assistField.present -or -not [bool]$assistField.value) { throw 'Updated JSON does not set AudioAssist=true.' }
        } catch {
            $result.error = 'Updated JSON failed validation: ' + $_.Exception.Message
            return $result
        }

        $backupPath = New-ApexTraySettingsBackupPath -SettingsPath $Path -Sha256 $originalHash
        $sidecarPath = $backupPath + '.sha256'
        try {
            [System.IO.File]::WriteAllBytes($backupPath, $originalBytes)
            $backupHash = Get-ApexBytesSha256 -Bytes ([System.IO.File]::ReadAllBytes($backupPath))
            if ($backupHash -ne $originalHash) {
                throw ("Backup hash mismatch after copy: " + $backupHash)
            }
            $sidecar = $originalHash + "  " + [System.IO.Path]::GetFileName($backupPath) + "`n"
            [System.IO.File]::WriteAllText($sidecarPath, $sidecar, [System.Text.UTF8Encoding]::new($false))
        } catch {
            try { if (Test-Path -LiteralPath $backupPath) { Remove-Item -LiteralPath $backupPath -Force } } catch {}
            try { if (Test-Path -LiteralPath $sidecarPath) { Remove-Item -LiteralPath $sidecarPath -Force } } catch {}
            $result.error = 'A verified backup could not be created; original file was not changed: ' + $_.Exception.Message
            return $result
        }
        $result.backup_path = $backupPath
        $result.backup_sha256 = $originalHash

        $tmpPath = $Path + '.tmp.' + [System.Guid]::NewGuid().ToString('N')
        try {
            Write-ApexFileVerified -Path $tmpPath -Text $newText
            $tmpHash = Get-ApexBytesSha256 -Bytes ([System.IO.File]::ReadAllBytes($tmpPath))
            [System.IO.File]::Replace($tmpPath, $Path, [NullString]::Value)
            $finalBytes = [System.IO.File]::ReadAllBytes($Path)
            $finalHash = Get-ApexBytesSha256 -Bytes $finalBytes
            if ($finalHash -ne $tmpHash) { throw 'Final file hash does not match the verified temp file.' }
            $finalText = [System.Text.Encoding]::UTF8.GetString($finalBytes)
            if ($finalText.Length -gt 0 -and $finalText[0] -eq [char]0xFEFF) { $finalText = $finalText.Substring(1) }
            $finalNode = [System.Text.Json.Nodes.JsonNode]::Parse($finalText)
            if ($finalNode -isnot [System.Text.Json.Nodes.JsonObject]) { throw 'Final settings JSON root is not an object.' }
            $finalField = Get-ApexTrayAudioAssistField -Root $finalNode
            if (-not $finalField.ok) { throw ('Final settings JSON validation failed: ' + $finalField.error) }
            if (-not $finalField.present -or -not [bool]$finalField.value) { throw 'Final settings JSON does not set AudioAssist=true.' }
            if (-not (Test-ApexTraySettingsEquivalentWithoutAudioAssist -ExpectedJson $originalText -ActualJson $finalText)) {
                throw 'Final settings JSON no longer matches the original apart from AudioAssist.'
            }
            $result.sha_after = $finalHash
        } catch {
            if (Test-Path -LiteralPath $tmpPath) {
                try { Remove-Item -LiteralPath $tmpPath -Force } catch {}
            }
            $result.error = 'Atomic settings replace failed; a backup exists but the file may be unchanged: ' + $_.Exception.Message
            return $result
        }
        if (Test-Path -LiteralPath $tmpPath) {
            try { Remove-Item -LiteralPath $tmpPath -Force } catch {}
        }
        $result.ok = $true
        $result.status = 'updated'
        $result.message = 'Audio assist enabled; only AudioAssist changed. Backup: ' + $backupPath
        return $result
    }

    if ($DryRun) {
        $result.ok = $true
        $result.status = 'would_create'
        $result.message = 'DryRun: would create a complete default settings file with AudioAssist=true; nothing is written.'
        return $result
    }

    $newText = New-ApexTraySettingsDefaultJson -AudioAssist $true
    try {
        $parsedNew = [System.Text.Json.Nodes.JsonNode]::Parse($newText)
        if ($parsedNew -isnot [System.Text.Json.Nodes.JsonObject]) { throw 'Default JSON root is not an object.' }
    } catch {
        $result.error = 'Default settings JSON failed validation: ' + $_.Exception.Message
        return $result
    }
    $dir = [System.IO.Path]::GetDirectoryName($Path)
    try {
        if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
            [System.IO.Directory]::CreateDirectory($dir) | Out-Null
        }
    } catch {
        $result.error = 'Settings directory could not be created: ' + $_.Exception.Message
        return $result
    }
    $tmpPath = $Path + '.tmp.' + [System.Guid]::NewGuid().ToString('N')
    try {
        Write-ApexFileVerified -Path $tmpPath -Text $newText
        if (Test-Path -LiteralPath $Path) {
            throw 'A settings file appeared while preparing the update; nothing was overwritten.'
        }
        [System.IO.File]::Move($tmpPath, $Path, $false)
        $finalBytes = [System.IO.File]::ReadAllBytes($Path)
        $finalHash = Get-ApexBytesSha256 -Bytes $finalBytes
        $finalText = [System.Text.Encoding]::UTF8.GetString($finalBytes)
        if ($finalText.Length -gt 0 -and $finalText[0] -eq [char]0xFEFF) { $finalText = $finalText.Substring(1) }
        $finalNode = [System.Text.Json.Nodes.JsonNode]::Parse($finalText)
        $finalField = Get-ApexTrayAudioAssistField -Root $finalNode
        if (-not $finalField.ok) { throw ('Created settings JSON validation failed: ' + $finalField.error) }
        if (-not $finalField.present -or -not [bool]$finalField.value) { throw 'Created settings JSON does not set AudioAssist=true.' }
        if ($finalText -cne $newText) { throw 'Created settings file does not match the verified content.' }
        $result.sha_after = $finalHash
    } catch {
        if (Test-Path -LiteralPath $tmpPath) {
            try { Remove-Item -LiteralPath $tmpPath -Force } catch {}
        }
        $result.error = 'Settings file could not be created: ' + $_.Exception.Message
        return $result
    }
    $result.ok = $true
    $result.status = 'created'
    $result.created = $true
    $result.message = 'Created default ASB Tray settings with audio assist enabled; no backup was needed.'
    return $result
}

function Get-ApexStopActiveSessionsDecision {
    param(
        [AllowNull()][object]$State,
        [AllowNull()][object]$Paths
    )
    $asb = Get-ApexProp $State 'asb' $null
    $active = [bool](Get-ApexProp $asb 'bridge_active' $false)
    $enginePath = [string](Get-ApexProp $Paths 'asb_engine_path' '')
    $engineExists = [bool](Get-ApexProp $Paths 'asb_engine_exists' $false)
    if (-not $active) {
        return [pscustomobject]@{
            needed = $false
            engine_path = $enginePath
            blocker = $null
            skip_reason = 'No active ASB bridge process (tray/engine/viiper) detected.'
        }
    }
    if (-not $engineExists -or [string]::IsNullOrWhiteSpace($enginePath)) {
        return [pscustomobject]@{
            needed = $false
            engine_path = $enginePath
            blocker = "ASB bridge is active but ApexSenseBridge.exe was not found (expected: $enginePath)."
            skip_reason = $null
        }
    }
    return [pscustomobject]@{ needed = $true; engine_path = $enginePath; blocker = $null; skip_reason = $null }
}
