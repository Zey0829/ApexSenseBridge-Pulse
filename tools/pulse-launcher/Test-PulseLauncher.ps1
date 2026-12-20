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
    Assert-True ($settings.ExcludedGames -contains "ForzaHorizon6.exe") "Forza Horizon 6 is excluded from the community bridge"
    Assert-True ($settings.ExcludedGames -contains "F1_24.exe") "F1 24 is excluded from the community bridge"
    Assert-True ($settings.ExcludedGames -contains "r5apex.exe") "Apex Legends passthrough is excluded"
    Assert-True (-not ($settings.ExcludedGames -contains "SB-Win64-Shipping.exe")) "Stellar Blade stays on the community path"
    Assert-True (-not ($settings.ExcludedGames -contains "Wuthering Waves.exe")) "Wuthering Waves stays on the community path"
    $state = Get-Content -LiteralPath (Join-Path $fresh "pulse_state.json") -Raw | ConvertFrom-Json
    Assert-True ($state.configured -eq $true) "state records configuration"
    Assert-True ($state.auto_excluded.Count -gt 0) "state records the managed exclusions"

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