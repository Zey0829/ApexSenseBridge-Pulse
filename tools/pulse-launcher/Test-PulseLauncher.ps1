param(
    [string]$LauncherPath = ""
)

$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent (Split-Path -Parent $here)
if ([string]::IsNullOrWhiteSpace($LauncherPath)) {
    $LauncherPath = Join-Path $repoRoot "build-win\Release\ApexSenseBridgePulse.exe"
}
if (-not (Test-Path -LiteralPath $LauncherPath -PathType Leaf)) {
    throw "Launcher not found: $LauncherPath. Build it with tools\pulse-launcher\build-launcher.ps1."
}

$script:assertions = 0
$script:failures = 0
function Assert-True([bool]$Condition, [string]$Message) {
    $script:assertions++
    if (-not $Condition) {
        $script:failures++
        Write-Output ("FAIL: " + $Message)
    }
}
function Invoke-Configure([string]$Root, [string]$DataDir, [string]$OfficialTable = "") {
    $oldRoot = $env:APEX_PULSE_CONFIG_ROOT
    $oldData = $env:APEX_PULSE_DATA_DIR
    $oldTable = $env:APEX_PULSE_OFFICIAL_TABLE
    $env:APEX_PULSE_CONFIG_ROOT = $Root
    $env:APEX_PULSE_DATA_DIR = $DataDir
    if ([string]::IsNullOrWhiteSpace($OfficialTable)) { Remove-Item Env:APEX_PULSE_OFFICIAL_TABLE -ErrorAction SilentlyContinue }
    else { $env:APEX_PULSE_OFFICIAL_TABLE = $OfficialTable }
    try {
        $process = Start-Process -FilePath $LauncherPath -ArgumentList "--configure" -Wait -PassThru
        return $process.ExitCode
    }
    finally {
        $env:APEX_PULSE_CONFIG_ROOT = $oldRoot
        $env:APEX_PULSE_DATA_DIR = $oldData
        if ($null -eq $oldTable) { Remove-Item Env:APEX_PULSE_OFFICIAL_TABLE -ErrorAction SilentlyContinue }
        else { $env:APEX_PULSE_OFFICIAL_TABLE = $oldTable }
    }
}
function Read-Settings([string]$Root) {
    return Get-Content -LiteralPath (Join-Path $Root "tray_settings.json") -Raw | ConvertFrom-Json
}
function New-TestRoot([string]$Name) {
    $root = Join-Path $env:TEMP ("apex-pulse-launcher-" + $Name + "-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    return $root
}

$roots = New-Object System.Collections.Generic.List[string]
try {
    # 1. Fresh settings: automatic routing defaults and real official-table exclusions.
    $fresh = New-TestRoot "fresh"
    $roots.Add($fresh)
    $code = Invoke-Configure $fresh (Join-Path $repoRoot "data")
    Assert-True ($code -eq 0) "fresh configure exit code is 0"
    $settings = Read-Settings $fresh
    Assert-True ($settings.AudioAssist -eq $true) "fresh settings enable AudioAssist"
    Assert-True ($settings.AutoDetectGames -eq $true) "fresh settings enable AutoDetectGames"
    Assert-True ($settings.PulseAutoRouting -eq $true) "fresh settings enable PulseAutoRouting"
    Assert-True ($settings.PulseTelemetryRouting -eq $true) "fresh settings enable PulseTelemetryRouting"
    Assert-True (-not ($settings.ExcludedGames -contains "ForzaHorizon6.exe")) "Forza Horizon 6 uses the telemetry route and is not excluded"
    Assert-True ($settings.ExcludedGames -contains "F1_24.exe") "F1 24 is excluded from the community bridge"
    Assert-True ($settings.ExcludedGames -contains "r5apex.exe") "Apex Legends passthrough is excluded"
    Assert-True (-not ($settings.ExcludedGames -contains "SB-Win64-Shipping.exe")) "Stellar Blade stays on the community path"
    Assert-True (-not ($settings.ExcludedGames -contains "Wuthering Waves.exe")) "Wuthering Waves stays on the community path"
    $state = Get-Content -LiteralPath (Join-Path $fresh "pulse_state.json") -Raw | ConvertFrom-Json
    Assert-True ($state.configured -eq $true) "state records configuration"
    Assert-True ($state.auto_excluded.Count -gt 0) "state records the managed exclusions"
    Assert-True ($state.telemetry.enabled -eq $true) "state telemetry block is enabled"
    Assert-True ($state.telemetry.udp_port -eq 5301) "state telemetry udp_port is 5301"
    Assert-True ($state.telemetry.redline_percent -eq 92) "state telemetry redline_percent is 92"
    Assert-True ($state.telemetry.redline_release_percent -eq 85) "state telemetry redline_release_percent is 85"
    Assert-True ($state.telemetry.top_gear -eq 0) "state telemetry top_gear defaults to 0"
    foreach ($telemetryExe in @("ForzaHorizon4.exe", "ForzaHorizon5.exe", "ForzaHorizon6.exe", "forza_gaming.desktop.x64_release_final.exe", "forza_steamworks_release_final.exe", "ForzaMotorsport7.exe")) {
        Assert-True ($state.telemetry.executables -contains $telemetryExe) ("state telemetry executables contains " + $telemetryExe)
    }

    # 2. Second run is idempotent and does not create another backup.
    $bakBefore = @(Get-ChildItem -LiteralPath $fresh -File -Filter "tray_settings.json.bak.*").Count
    $code = Invoke-Configure $fresh (Join-Path $repoRoot "data")
    $bakAfter = @(Get-ChildItem -LiteralPath $fresh -File -Filter "tray_settings.json.bak.*").Count
    Assert-True ($code -eq 0) "second configure exit code is 0"
    Assert-True ($bakAfter -eq $bakBefore) "second configure does not rewrite settings or add a backup"

    # 3. Existing settings keep user entries; stale managed entries are removed.
    $existing = New-TestRoot "existing"
    $roots.Add($existing)
    $data = Join-Path $existing "data"
    New-Item -ItemType Directory -Path $data -Force | Out-Null
    @{
        schema_version = 1
        audio_assist = $true
        auto_detect_games = $true
        racing_name_keywords = @("racing")
        forced_official_executables = @("GameB.exe")
        forced_passthrough_executables = @("pass.exe")
        force_community_executables = @("RaceOverride.exe")
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $data "pulse_routes.json") -Encoding UTF8
    @{
        games = @(
            @{ title = "Race A"; normalized = "racea"; executables = @("racing_a.exe"); steamAppId = 111 },
            @{ title = "Race Override"; normalized = "raceoverride"; executables = @("raceoverride.exe"); steamAppId = 222 }
        )
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $data "supported_games.json") -Encoding UTF8
    $official = @(
        @{ GameName = "赛车A"; EnGameName = "Racing Game A"; ProcessGameName = "RaceA"; ExeName = "RaceA.exe"; platform_game_ids = "111" },
        @{ GameName = "覆盖赛车"; EnGameName = "Racing Override"; ProcessGameName = "RaceOverride"; ExeName = "RaceOverride.exe"; platform_game_ids = "222" },
        @{ GameName = "休闲"; EnGameName = "Chill"; ProcessGameName = "Chill"; ExeName = "Chill.exe" },
        @{ GameName = "B"; EnGameName = "Game B"; ProcessGameName = "GameB"; ExeName = "GameB.exe" }
    )
    $officialPath = Join-Path $existing "official.json"
    ConvertTo-Json -InputObject $official -Depth 8 | Set-Content -LiteralPath $officialPath -Encoding UTF8
    @{
        AutoDetectGames = $false
        AudioAssist = $false
        PulseAutoRouting = $false
        ExcludedGames = @("UserGame", "StaleAuto")
        CustomKeep = "yes"
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $existing "tray_settings.json") -Encoding UTF8
    @{ configured = $true; auto_excluded = @("StaleAuto", "OldAuto") } |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $existing "pulse_state.json") -Encoding UTF8

    $code = Invoke-Configure $existing $data $officialPath
    Assert-True ($code -eq 0) "existing configure exit code is 0"
    $settings = Read-Settings $existing
    Assert-True ($settings.AudioAssist -eq $false) "existing AudioAssist choice is preserved"
    Assert-True ($settings.AutoDetectGames -eq $false) "existing AutoDetectGames choice is preserved"
    Assert-True ($settings.PulseAutoRouting -eq $false) "existing PulseAutoRouting choice is preserved"
    Assert-True ($settings.CustomKeep -eq "yes") "unrelated user settings are preserved"
    Assert-True ($settings.ExcludedGames -contains "UserGame") "user exclusions are preserved"
    Assert-True (-not ($settings.ExcludedGames -contains "StaleAuto")) "stale managed exclusions are removed"
    Assert-True (-not ($settings.ExcludedGames -contains "OldAuto")) "old managed exclusions are removed"
    Assert-True (-not ($settings.ExcludedGames -contains "RaceA.exe")) "routing off does not add official race exclusion"
    Assert-True (-not ($settings.ExcludedGames -contains "pass.exe")) "routing off does not add passthrough exclusion"
    $state = Get-Content -LiteralPath (Join-Path $existing "pulse_state.json") -Raw | ConvertFrom-Json
    Assert-True ($state.auto_excluded.Count -gt 0) "state keeps computed auto exclusions for the Tray switch"
    Assert-True (@(Get-ChildItem -LiteralPath $existing -File -Filter "tray_settings.json.bak.*").Count -ge 1) "first write creates a backup"

    # Turning routing back on keeps the other UI choices and applies the managed exclusions.
    $raw = Get-Content -LiteralPath (Join-Path $existing "tray_settings.json") -Raw | ConvertFrom-Json
    $raw.PulseAutoRouting = $true
    $raw | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $existing "tray_settings.json") -Encoding UTF8
    $code = Invoke-Configure $existing $data $officialPath
    Assert-True ($code -eq 0) "routing-on configure exit code is 0"
    $settings = Read-Settings $existing
    Assert-True ($settings.AudioAssist -eq $false) "routing switch keeps AudioAssist choice"
    Assert-True ($settings.AutoDetectGames -eq $false) "routing switch keeps AutoDetectGames choice"
    Assert-True ($settings.PulseAutoRouting -eq $true) "routing switch is read from settings"
    Assert-True ($settings.ExcludedGames -contains "RaceA.exe") "official race game executable is excluded"
    Assert-True ($settings.ExcludedGames -contains "racing_a.exe") "matched ASB executable is excluded"
    Assert-True ($settings.ExcludedGames -contains "GameB.exe") "forced official executable is excluded"
    Assert-True ($settings.ExcludedGames -contains "pass.exe") "forced passthrough is excluded"
    Assert-True (-not ($settings.ExcludedGames -contains "RaceOverride")) "force-community game is not excluded"
    Assert-True (-not ($settings.ExcludedGames -contains "Chill")) "non-racing official game is not excluded"

    # 4. Removing a racing entry from the official table clears only its managed exclusions.
    $officialAfter = @(@{ GameName = "休闲"; EnGameName = "Chill"; ProcessGameName = "Chill"; ExeName = "Chill.exe" })
    ConvertTo-Json -InputObject $officialAfter -Depth 8 | Set-Content -LiteralPath $officialPath -Encoding UTF8
    $code = Invoke-Configure $existing $data $officialPath
    Assert-True ($code -eq 0) "table change configure exit code is 0"
    $settings = Read-Settings $existing
    Assert-True ($settings.ExcludedGames -contains "UserGame") "table change keeps user exclusion"
    Assert-True (-not ($settings.ExcludedGames -contains "RaceA.exe")) "table change removes stale official race exclusion"
    Assert-True (-not ($settings.ExcludedGames -contains "GameB.exe")) "table change removes stale forced official exclusion"
    Assert-True ($settings.ExcludedGames -contains "pass.exe") "forced passthrough remains excluded"

    # 5. Telemetry routing: off falls back to official exclusions; on and forced_official
    #    overlap both favor the telemetry route; other routing rules stay intact.
    $telemetryRoot = New-TestRoot "telemetry"
    $roots.Add($telemetryRoot)
    $tdata = Join-Path $telemetryRoot "data"
    New-Item -ItemType Directory -Path $tdata -Force | Out-Null
    @{
        schema_version = 1
        audio_assist = $true
        auto_detect_games = $true
        auto_route = $true
        racing_name_keywords = @("forza", "racing")
        forced_official_executables = @("ForzaTest.exe", "OtherOfficial.exe")
        forced_passthrough_executables = @("pass.exe")
        force_community_executables = @("RaceOverride.exe")
        telemetry_enabled = $true
        telemetry_executables = @('"C:\Games\ForzaTest.exe"', "forzatest.exe", "ForzaHorizon6.exe")
        telemetry_top_gear = 7
        telemetry_udp_port = 5301
        telemetry_redline_percent = 92
        telemetry_redline_release_percent = 85
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $tdata "pulse_routes.json") -Encoding UTF8
    @{
        games = @(
            @{ title = "Forza Test"; normalized = "forzatest"; executables = @("forzat_extra.exe"); steamAppId = 333 },
            @{ title = "Racing Game A"; normalized = "racinggamea"; executables = @("racing_a.exe"); steamAppId = 111 }
        )
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $tdata "supported_games.json") -Encoding UTF8
    $tofficial = @(
        @{ GameName = "Forza Test"; EnGameName = "Forza Test"; ProcessGameName = "ForzaTest"; ExeName = "ForzaTest.exe"; platform_game_ids = "333" },
        @{ GameName = "Forza Horizon 6"; EnGameName = "Forza Horizon 6"; ProcessGameName = "ForzaHorizon6"; ExeName = "ForzaHorizon6.exe" },
        @{ GameName = "Racing Game A"; EnGameName = "Racing Game A"; ProcessGameName = "RaceA"; ExeName = "RaceA.exe"; platform_game_ids = "111" },
        @{ GameName = "Other Official"; EnGameName = "Other Official"; ProcessGameName = "OtherOfficial"; ExeName = "OtherOfficial.exe" },
        @{ GameName = "Race Override"; EnGameName = "Race Override"; ProcessGameName = "RaceOverride"; ExeName = "RaceOverride.exe" },
        @{ GameName = "Chill"; EnGameName = "Chill"; ProcessGameName = "Chill"; ExeName = "Chill.exe" }
    )
    $tofficialPath = Join-Path $telemetryRoot "official.json"
    ConvertTo-Json -InputObject $tofficial -Depth 8 | Set-Content -LiteralPath $tofficialPath -Encoding UTF8
    @{
        AutoDetectGames = $false
        AudioAssist = $true
        PulseAutoRouting = $true
        PulseTelemetryRouting = $false
        ExcludedGames = @("UserGame")
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $telemetryRoot "tray_settings.json") -Encoding UTF8
    @{ configured = $true; auto_excluded = @() } |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $telemetryRoot "pulse_state.json") -Encoding UTF8

    $code = Invoke-Configure $telemetryRoot $tdata $tofficialPath
    Assert-True ($code -eq 0) "telemetry-off configure exit code is 0"
    $settings = Read-Settings $telemetryRoot
    Assert-True ($settings.PulseTelemetryRouting -eq $false) "telemetry-off choice is preserved"
    Assert-True ($settings.ExcludedGames -contains "ForzaTest.exe") "telemetry off uses the forced official exclusion"
    Assert-True ($settings.ExcludedGames -contains "ForzaHorizon6.exe") "telemetry off uses the official exclusion for a telemetry exe"
    Assert-True ($settings.ExcludedGames -contains "forzat_extra.exe") "telemetry off keeps the ASB matched exe exclusion"
    Assert-True ($settings.ExcludedGames -contains "333") "telemetry off keeps the ASB steam id exclusion"
    Assert-True ($settings.ExcludedGames -contains "OtherOfficial.exe") "telemetry off keeps the non-telemetry forced official exclusion"
    $state = Get-Content -LiteralPath (Join-Path $telemetryRoot "pulse_state.json") -Raw | ConvertFrom-Json
    Assert-True ($state.telemetry.enabled -eq $true) "telemetry state keeps enabled=true when routing is off"
    Assert-True ($state.auto_excluded -contains "ForzaTest.exe") "telemetry-off auto exclusions include the telemetry exe"
    Assert-True ($state.telemetry.top_gear -eq 7) "telemetry state records top_gear from routes"
    Assert-True ($state.telemetry.executables.Count -eq 2) "telemetry executables are normalized and deduplicated"
    Assert-True (@($state.telemetry.executables | Where-Object { $_ -match '[\\/"]' }).Count -eq 0) "telemetry executables contain file names only"
    Assert-True ($state.telemetry.executables -contains "ForzaTest.exe") "path-configured telemetry executable is normalized to its file name"
    Assert-True ($state.telemetry.exclusions -contains "Forza Test") "state telemetry exclusions include the official title"
    Assert-True ($state.telemetry.exclusions -contains "forzatest") "state telemetry exclusions include the normalized title"
    Assert-True ($state.telemetry.exclusions -contains "ForzaTest.exe") "state telemetry exclusions include the executable alias"
    Assert-True ($state.telemetry.exclusions -contains "forzat_extra.exe") "state telemetry exclusions include matched ASB executables"
    Assert-True ($state.telemetry.exclusions -contains "333") "state telemetry exclusions include the matched Steam id"
    Assert-True ($state.telemetry.exclusions -contains "ForzaHorizon6.exe") "state telemetry exclusions include every telemetry route executable"
    Assert-True ($settings.ExcludedGames -contains "Forza Test") "telemetry off includes the telemetry title alias in settings exclusions"

    $raw = Get-Content -LiteralPath (Join-Path $telemetryRoot "tray_settings.json") -Raw | ConvertFrom-Json
    $raw.PulseTelemetryRouting = $true
    $raw | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $telemetryRoot "tray_settings.json") -Encoding UTF8
    $code = Invoke-Configure $telemetryRoot $tdata $tofficialPath
    Assert-True ($code -eq 0) "telemetry-on configure exit code is 0"
    $settings = Read-Settings $telemetryRoot
    Assert-True ($settings.PulseTelemetryRouting -eq $true) "telemetry-on choice is read from settings"
    Assert-True (-not ($settings.ExcludedGames -contains "ForzaTest.exe")) "telemetry route wins over the forced_official overlap"
    Assert-True (-not ($settings.ExcludedGames -contains "ForzaHorizon6.exe")) "telemetry exe is not excluded when telemetry is active"
    Assert-True (-not ($settings.ExcludedGames -contains "forzat_extra.exe")) "telemetry skips the ASB matched exe exclusion"
    Assert-True (-not ($settings.ExcludedGames -contains "333")) "telemetry skips the ASB steam id exclusion"
    Assert-True ($settings.ExcludedGames -contains "OtherOfficial.exe") "non-telemetry forced official exclusion stays"
    Assert-True ($settings.ExcludedGames -contains "RaceA.exe") "other official racing exclusion stays"
    Assert-True ($settings.ExcludedGames -contains "pass.exe") "forced passthrough exclusion stays"
    Assert-True (-not ($settings.ExcludedGames -contains "RaceOverride")) "force-community game stays on the community path"
    Assert-True (-not ($settings.ExcludedGames -contains "Chill")) "non-racing official game stays on the community path"
    Assert-True ($settings.ExcludedGames -contains "UserGame") "user exclusion stays"
    $state = Get-Content -LiteralPath (Join-Path $telemetryRoot "pulse_state.json") -Raw | ConvertFrom-Json
    Assert-True ($state.telemetry.enabled -eq $true) "telemetry state keeps enabled=true when routing is on"
    Assert-True ($state.telemetry.udp_port -eq 5301) "telemetry state keeps udp_port"
    Assert-True ($state.telemetry.redline_percent -eq 92) "telemetry state keeps redline_percent"
    Assert-True ($state.telemetry.redline_release_percent -eq 85) "telemetry state keeps redline_release_percent"
    Assert-True ($state.telemetry.top_gear -eq 7) "telemetry-on state keeps top_gear"
    Assert-True (-not ($state.auto_excluded -contains "ForzaTest.exe")) "telemetry-on auto exclusions drop the telemetry exe"
    Assert-True (-not ($settings.ExcludedGames -contains "Forza Test")) "telemetry-on keeps the title alias out of settings exclusions"
    Assert-True (-not ($settings.ExcludedGames -contains "ForzaTest")) "telemetry-on keeps the exe stem out of settings exclusions"
    Assert-True ($state.telemetry.exclusions -contains "Forza Test") "telemetry-on state keeps the title alias"
    Assert-True ($state.telemetry.exclusions -contains "ForzaTest.exe") "telemetry-on state keeps the executable alias"
    Assert-True ($state.telemetry.exclusions -contains "333") "telemetry-on state keeps the Steam id alias"
    Assert-True ($state.telemetry.exclusions -contains "forzat_extra.exe") "telemetry-on state keeps the matched ASB executable alias"
    Assert-True (-not ($state.telemetry.exclusions -contains "OtherOfficial.exe")) "non-telemetry games stay out of telemetry exclusions"

    # telemetry_enabled=false in routes wins over PulseTelemetryRouting=true and returns to official routing.
    $rawRoutes = Get-Content -LiteralPath (Join-Path $tdata "pulse_routes.json") -Raw | ConvertFrom-Json
    $rawRoutes.telemetry_enabled = $false
    $rawRoutes | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $tdata "pulse_routes.json") -Encoding UTF8
    $code = Invoke-Configure $telemetryRoot $tdata $tofficialPath
    Assert-True ($code -eq 0) "telemetry-disabled configure exit code is 0"
    $settings = Read-Settings $telemetryRoot
    Assert-True ($settings.ExcludedGames -contains "ForzaTest.exe") "telemetry_enabled=false returns to official exclusions"
    $state = Get-Content -LiteralPath (Join-Path $telemetryRoot "pulse_state.json") -Raw | ConvertFrom-Json
    Assert-True ($state.telemetry.enabled -eq $false) "telemetry state records enabled=false"

    # 6. force_community wins over telemetry: the game leaves the telemetry route and is
    #    never auto-excluded, while other telemetry games keep their alias list.
    $overrideRoot = New-TestRoot "force-community"
    $roots.Add($overrideRoot)
    $odata = Join-Path $overrideRoot "data"
    New-Item -ItemType Directory -Path $odata -Force | Out-Null
    @{
        schema_version = 1
        audio_assist = $true
        auto_detect_games = $true
        auto_route = $true
        racing_name_keywords = @("forza", "racing")
        forced_official_executables = @("ForzaTest.exe", "ForzaHorizon6.exe")
        force_community_executables = @("ForzaTest.exe", "RaceOverride.exe")
        telemetry_enabled = $true
        telemetry_executables = @('"C:\Games\ForzaTest.exe"', "ForzaHorizon6.exe")
        telemetry_top_gear = 99
        telemetry_udp_port = 5302
        telemetry_redline_percent = 90
        telemetry_redline_release_percent = 80
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $odata "pulse_routes.json") -Encoding UTF8
    @{
        games = @(
            @{ title = "Forza Test"; normalized = "forzatest"; executables = @("forzat_extra.exe"); steamAppId = 333 },
            @{ title = "Forza Horizon 6"; normalized = "forzahorizon6"; executables = @("ForzaHorizon6.exe"); steamAppId = 444 }
        )
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $odata "supported_games.json") -Encoding UTF8
    $oOfficial = @(
        @{ GameName = "Forza Test"; EnGameName = "Forza Test"; ProcessGameName = "ForzaTest"; ExeName = "ForzaTest.exe"; platform_game_ids = "333" },
        @{ GameName = "Forza Horizon 6"; EnGameName = "Forza Horizon 6"; ProcessGameName = "ForzaHorizon6"; ExeName = "ForzaHorizon6.exe"; platform_game_ids = "444" },
        @{ GameName = "Race Override"; EnGameName = "Race Override"; ProcessGameName = "RaceOverride"; ExeName = "RaceOverride.exe" }
    )
    $oOfficialPath = Join-Path $overrideRoot "official.json"
    ConvertTo-Json -InputObject $oOfficial -Depth 8 | Set-Content -LiteralPath $oOfficialPath -Encoding UTF8
    @{
        AutoDetectGames = $true
        AudioAssist = $true
        PulseAutoRouting = $true
        PulseTelemetryRouting = $true
        ExcludedGames = @("UserGame")
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $overrideRoot "tray_settings.json") -Encoding UTF8
    @{ configured = $true; auto_excluded = @() } |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $overrideRoot "pulse_state.json") -Encoding UTF8

    $code = Invoke-Configure $overrideRoot $odata $oOfficialPath
    Assert-True ($code -eq 0) "force-community configure exit code is 0"
    $settings = Read-Settings $overrideRoot
    $state = Get-Content -LiteralPath (Join-Path $overrideRoot "pulse_state.json") -Raw | ConvertFrom-Json
    Assert-True (-not ($state.telemetry.executables -contains "ForzaTest.exe")) "force_community removes the telemetry executable route"
    Assert-True ($state.telemetry.executables -contains "ForzaHorizon6.exe") "other telemetry executables remain"
    Assert-True (-not ($state.telemetry.exclusions -contains "ForzaTest.exe")) "force_community game is not in telemetry exclusions"
    Assert-True (-not ($state.telemetry.exclusions -contains "Forza Test")) "force_community title is not in telemetry exclusions"
    Assert-True (-not ($state.telemetry.exclusions -contains "forzat_extra.exe")) "force_community ASB exe is not in telemetry exclusions"
    Assert-True (-not ($state.telemetry.exclusions -contains "333")) "force_community Steam id is not in telemetry exclusions"
    Assert-True (-not ($settings.ExcludedGames -contains "ForzaTest.exe")) "force_community game is not auto-excluded"
    Assert-True (-not ($settings.ExcludedGames -contains "Forza Test")) "force_community title is not auto-excluded"
    Assert-True (-not ($state.auto_excluded -contains "ForzaTest.exe")) "force_community game is not in state auto_excluded"
    Assert-True ($state.telemetry.exclusions -contains "ForzaHorizon6.exe") "remaining telemetry exclusions keep the other route"
    Assert-True ($state.telemetry.exclusions -contains "Forza Horizon 6") "remaining telemetry exclusions keep the other title"
    Assert-True ($state.telemetry.exclusions -contains "444") "remaining telemetry exclusions keep the other Steam id"
    Assert-True (-not ($settings.ExcludedGames -contains "ForzaHorizon6.exe")) "remaining telemetry executable stays out of settings exclusions"
    Assert-True ($state.telemetry.top_gear -eq 12) "telemetry top_gear clamps to 12"
    Assert-True ($state.telemetry.udp_port -eq 5302) "telemetry udp_port follows routes"
    Assert-True ($state.telemetry.redline_percent -eq 90) "telemetry redline_percent follows routes"
    Assert-True ($state.telemetry.redline_release_percent -eq 80) "telemetry redline_release_percent follows routes"

    # 6b. force_community by game title also resolves the official exe and wins over telemetry.
    $titleRoot = New-TestRoot "force-community-title"
    $roots.Add($titleRoot)
    $tdata2 = Join-Path $titleRoot "data"
    New-Item -ItemType Directory -Path $tdata2 -Force | Out-Null
    @{
        schema_version = 1
        audio_assist = $true
        auto_detect_games = $true
        auto_route = $true
        racing_name_keywords = @("forza")
        forced_official_executables = @("ForzaHorizon6.exe")
        force_community_executables = @("Forza Horizon 6")
        telemetry_enabled = $true
        telemetry_executables = @("ForzaHorizon6.exe", "ForzaHorizon6Store.exe", "ForzaTest.exe", "ForzaMotorsport7.exe")
        telemetry_top_gear = 0
        telemetry_udp_port = 5301
        telemetry_redline_percent = 92
        telemetry_redline_release_percent = 85
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $tdata2 "pulse_routes.json") -Encoding UTF8
    @{
        games = @(
            @{ title = "Forza Test"; normalized = "forzatest"; executables = @("forzatest.exe"); steamAppId = 333 },
            @{ title = "Forza Horizon 6"; normalized = "forzahorizon6"; executables = @("ForzaHorizon6.exe", "ForzaHorizon6Store.exe"); steamAppId = 444 },
            @{ title = "Forza Motorsport 7"; normalized = "forzamotorsport7"; steamAppId = 0 }
        )
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $tdata2 "supported_games.json") -Encoding UTF8
    @{
        AutoDetectGames = $true
        AudioAssist = $true
        PulseAutoRouting = $true
        PulseTelemetryRouting = $true
        ExcludedGames = @("UserGame")
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $titleRoot "tray_settings.json") -Encoding UTF8
    @{ configured = $true; auto_excluded = @() } |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $titleRoot "pulse_state.json") -Encoding UTF8

    $titleOfficial = @(
        @{ GameName = "Forza Test"; EnGameName = "Forza Test"; ProcessGameName = "ForzaTest"; ExeName = "ForzaTest.exe"; platform_game_ids = "333" },
        @{ GameName = "Forza Horizon 6"; EnGameName = "Forza Horizon 6"; ProcessGameName = "ForzaHorizon6"; ProcessGameNames = "ForzaHorizon6,ForzaHorizon6Store"; ExeName = "ForzaHorizon6.exe"; platform_game_ids = "444" }
    )
    $titleOfficialPath = Join-Path $titleRoot "official.json"
    ConvertTo-Json -InputObject $titleOfficial -Depth 8 | Set-Content -LiteralPath $titleOfficialPath -Encoding UTF8

    $code = Invoke-Configure $titleRoot $tdata2 $titleOfficialPath
    Assert-True ($code -eq 0) "force-community title configure exit code is 0"
    $titleSettings = Read-Settings $titleRoot
    $titleState = Get-Content -LiteralPath (Join-Path $titleRoot "pulse_state.json") -Raw | ConvertFrom-Json
    Assert-True (-not ($titleState.telemetry.executables -contains "ForzaHorizon6.exe")) "force_community title removes the telemetry executable route"
    Assert-True (-not ($titleState.telemetry.executables -contains "ForzaHorizon6Store.exe")) "force_community title removes every exe of the same game"
    Assert-True ($titleState.telemetry.executables -contains "ForzaTest.exe") "force_community title keeps other telemetry executables"
    Assert-True (-not ($titleState.telemetry.exclusions -contains "ForzaHorizon6.exe")) "force_community title game is not in telemetry exclusions"
    Assert-True (-not ($titleState.telemetry.exclusions -contains "ForzaHorizon6Store.exe")) "force_community title game alternate exe is not in telemetry exclusions"
    Assert-True (-not ($titleState.telemetry.exclusions -contains "Forza Horizon 6")) "force_community title game name is not in telemetry exclusions"
    Assert-True (-not ($titleSettings.ExcludedGames -contains "ForzaHorizon6.exe")) "force_community title game is not auto-excluded"
    Assert-True (-not ($titleSettings.ExcludedGames -contains "ForzaHorizon6Store.exe")) "force_community title alternate exe is not auto-excluded"
    Assert-True (-not ($titleState.auto_excluded -contains "ForzaHorizon6.exe")) "force_community title game is not in state auto_excluded"
    Assert-True ($titleState.telemetry.exclusions -contains "ForzaTest.exe") "force_community title keeps remaining telemetry exclusions"
    Assert-True ($titleState.telemetry.exclusions -contains "Forza Motorsport 7") "supported_games title is recorded for telemetry exe outside the official table"
    Assert-True ($titleState.telemetry.exclusions -contains "forzamotorsport7") "supported_games normalized name is recorded for telemetry exe outside the official table"

    if ($script:failures -gt 0) {
        Write-Output ("PULSE_LAUNCHER_TESTS_FAILED: " + $script:failures + " of " + $script:assertions + " assertions")
        exit 1
    }
    Write-Output ("PULSE_LAUNCHER_TESTS_OK: " + $script:assertions + " assertions")
    exit 0
}
finally {
    foreach ($root in $roots) {
        try { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
}