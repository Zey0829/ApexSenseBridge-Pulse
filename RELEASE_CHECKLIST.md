# ApexSenseBridge Pulse Release Checklist

Use this checklist for every public ApexSenseBridge Pulse installer release.
Driver lifecycle tests must run in disposable Windows virtual machines with a
snapshot and a recovery input path; do not test USB filter removal on a
development workstation.

## Signing policy

- The Pulse installer, portable package, Tray, engine and launcher are built
  locally and are unsigned. Windows SmartScreen may show an unknown publisher
  warning.
- `libVIIPER.dll` and `viiper.exe` are taken from the upstream
  `v0.9.0-asb3` prebuilt package and carry the project test certificate; they
  are not rebuilt here.
- `update-app.ps1` and the Tray update checker accept an unsigned Pulse setup
  only when the release asset is `ApexSenseBridge-Pulse-Setup-*.exe` from the
  Pulse GitHub download path, the product is `ApexSenseBridge Pulse` and the
  version matches the release tag. Signed setups still go through the
  Authenticode and publisher checks. Users on 1.2.1 or older see the identity
  error once and install 1.3.0 manually; updates from 1.3.0 onward install
  from the update button.
- The upstream SignPath workflow is limited to `ReynArts/ApexSenseBridge`.
  Do not rely on the GitHub Actions release workflow to build or sign Pulse
  assets.

## Build and packaging gates

- Version and release label are `X.Y.Z` and `X.Y.Z-pulse`, for example
  `1.3.0` and `1.3.0-pulse`.
- Version contract passes:
  `pwsh -File .\scripts\verify-version-consistency.ps1 -ExpectedVersion 1.3.0-pulse`.
- Native build and all engine tests pass:
  `pwsh -File .\scripts\build-windows.ps1`, then
  `ctest --test-dir .\build-win -C Release --output-on-failure`.
  The two environment contract tests that need installer fixtures
  (`portable_driver_helper` and `updater_identity_contract`) must pass under
  PowerShell 7 with the pinned installers present.
- Tray and Playnite projects target .NET Framework 4.8.1 and build without
  overrides; Tray learning tests pass
  (`pwsh -File .\scripts\test-tray-learning.ps1`).
- Pulse launcher and router tests pass
  (`tools\pulse-launcher\Test-PulseLauncher.ps1`,
  `tools\apex-router\tests\Test-Router.ps1`).
- `scripts\build-pulse-runtime.ps1` assembles `dist\runtime-<label>` from
  `build-win\Release`, data, docs, licenses and verified drivers. It refuses
  legacy `ApexSenseBridgeUpdater.exe` and `VIIPER-v0.7.0-asb.patch`.
- `scripts\build-pulse-installer.ps1` builds
  `dist\ApexSenseBridge-Pulse-Setup-<label>.exe` and
  `scripts\build-portable.ps1 -SkipBuild` builds
  `dist\ApexSenseBridge-Pulse-<label>-Portable.zip`.
- `scripts\finalize-pulse-artifacts.ps1` creates `dist\Apex5-Router.zip` and
  `dist\SHA256SUMS.txt` (exactly Setup, Portable, Router, uppercase SHA-256)
  for the same build.
- Artifact contract passes:
  `pwsh -File .\scripts\verify-version-consistency.ps1 -CheckPulseArtifacts`.
- Portable ZIP contains `ApexSenseBridgePulse.exe`, `Data\pulse_routes.json`,
  `Data\supported_games.json`, `Licenses\LICENSE-GPL-3.0.txt`,
  `Licenses\VIIPER-v0.9.0-asb.patch` and `VIIPER` `v0.9.0-asb3` binaries; it
  contains no `ApexSenseBridgeUpdater.exe` and no 0.7.0 files.
- Installer contains the same runtime files plus the GPL license page, keeps
  product name `ApexSenseBridge Pulse`, AppId
  `{B7F1D4E2-3C8A-4A64-9F6E-2A5C4E6D8F01}`, and has no anonymous statistics
  task enabled by default.

## Release publication

- Build everything from the final committed tree, then create the release
  with `gh release create v<label>` using the annotated tag name
  `v<label>`, title `ApexSenseBridge Pulse <label>`, `prerelease=false` and
  `make_latest=true`. Do not push a `v*` tag by hand.
- Attach exactly these assets:
  `ApexSenseBridge-Pulse-Setup-<label>.exe`,
  `ApexSenseBridge-Pulse-<label>-Portable.zip`, `Apex5-Router.zip` and
  `SHA256SUMS.txt`.
- Release body is `RELEASE_NOTES_<version>.md` plus the SHA-256 list.
- `dist` must not be used as an upload wildcard: old setup or portable files
  from earlier versions must not be uploaded.

## Clean-VM install and uninstall matrix

- No prerequisites installed: setup installs pinned USBip and HidHide, records
  verified HidHide provenance, and requests a restart.
- Exact prerequisites already installed: setup reuses them and never claims
  ownership; uninstall leaves both untouched.
- Upgrade from the previous Pulse release: settings and Playnite profiles
  survive, and legacy ownership state cannot authorize driver removal.
- Normal interactive uninstall, choose **No** for both prompts: application and
  extension code are removed; USBip, HidHide and user data remain.
- Silent uninstall: USBip, HidHide and user data remain.
- Silent uninstall with `/REMOVEUSERDATA`: only user data is additionally
  removed; both drivers remain.
- Existing mismatched, incomplete or orphaned USBip/HidHide state: setup stops
  with recovery guidance and does not attempt an in-place driver replacement.
- After every uninstall scenario and restart, verify keyboard and mouse input in
  Windows as well as controller enumeration in `joy.cpl`.

## Privacy checks

- The version statistics switch is off by default and no anonymous statistics
  are submitted.
- Bug reports open a GitHub Issue draft on the Pulse repository; no report data
  is sent to an upstream relay.
- Uninstall removes the installation settings key; user data is kept unless
  `/REMOVEUSERDATA` is passed.

## Hardware checks for 1.3.0

- APEX 5 (required for Forza telemetry): in Forza Horizon 4/5/6 or Forza
  Motorsport with Data Out enabled on `127.0.0.1:5301`, the official Forza
  trigger module disabled, and Pulse auto detection / auto routing / Forza
  telemetry all on, shifting produces the configured trigger click, redline
  warning works, and releasing or exiting returns triggers and grip rumble to
  normal.
- Forza telemetry with a non-default `telemetry_top_gear` (0–12) suppresses
  the redline warning at the configured top gear until RPM falls below the
  release threshold.
- Turning Forza telemetry off returns the Forza executables to the official
  route; F1 24 remains on the official route.
- APEX 6 Pro, firmware 9.0.7.6 or later: in the diagnostic center, a vibration
  on RT is felt on RT only, then the same on LT, and both triggers read 0 to
  255 afterwards.
- APEX 6 Pro, in a game: a one-trigger effect stays on its trigger, and
  `input_trigger_parked_reports` in `tray_bridge.log` is above 0.
- APEX 6 Pro `0x99` with firmware 9.0.8.6: turning left aims left; reconnect
  after power cycle restores triggers.
- APEX 4 or APEX 5, virtual DualSense as the Windows output device: a video and
  a game cutscene run at normal speed with speaker routing off, then on.
- Audio routing (off by default): enable speaker routing, stop and restart the
  session several times; sound returns to the chosen device. Enable
  microphone routing and confirm the Windows input level and game voice chat.
- Audio Assist: synthetic grip rumble and trigger effects obey the live
  strength slider and grip mute; a game sending empty trigger blocks or a
  native effect after audio assist does not leave a stuck effect; silent
  audio frames do not cut the synthetic grip rumble.
- Touchpad stick mode and SessionTuning live strength changes (trigger and
  grip) apply without restarting the bridge session.
- Controller off, a supported game in the foreground for one minute: one
  identity notification only; turn the controller on and the bridge starts by
  itself.

## Update-path checks

- Tray update check sees `ApexSenseBridge-Pulse-Setup-<label>.exe` on the
  Pulse repository and compares `-pulse` versions by their numeric part.
- On 1.3.0 and later, the update button accepts the unsigned Pulse setup from
  the expected repository URL and product/version match; on 1.2.1 or older,
  the button shows the identity error and opens the Release page.
- Manually downloading the setup and running it over the previous Pulse
  installation keeps settings and installs the new version.

## Game Bar widget

The widget is not part of the installer or portable package. Build it with
`scripts\build-widget.ps1` and verify it separately when it is distributed.

Record VM image, Windows build, existing prerequisite versions, choices made,
restart result and logs for every matrix row before publishing the release.
