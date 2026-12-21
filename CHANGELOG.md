# Changelog

## 1.2.1-pulse

ApexSenseBridge Pulse 1.2.1-pulse exposes the Pulse controls in the Tray settings page.

### Tray switches

- The Tray settings tab now has a Pulse card with **System audio haptics (Audio Assist)** and **Automatic routing** toggles plus a read-only route status row, using the existing SettingRow style and all nine languages.
- The launcher now treats `audio_assist`, `auto_detect_games` and `auto_route` in `pulse_routes.json` as first-run defaults and preserves the Tray choices across restarts. Turning automatic routing off removes managed exclusions immediately while keeping user exclusions; turning it on restores them and recomputes on the next launch. Audio Assist takes effect on the next bridge session.

### Version

- Numeric version and release label move to `1.2.1` / `1.2.1-pulse` across the engine, Tray, updater, Playnite extension and installer metadata.

## 1.2.0-pulse

ApexSenseBridge Pulse 1.2.0-pulse turns the fork into a one-click, always-ready app.

### One-click setup

- **Real installer.** `ApexSenseBridge-Pulse-Setup-1.2.0-pulse.exe` (Inno Setup 6) installs the program,
  the pinned usbip-win2 0.9.8.0 and HidHide 1.5.230 drivers, the launcher, a desktop shortcut, a
  Start-menu entry, background autostart (Startup shortcut with `--background`) and an optional
  boot task that starts `Flydigi Space Station Service` for official racing games.
- **Portable edition** keeps the same layout and adds `ApexSenseBridgePulse.exe` next to the Tray.

### Automatic routing (`ApexSenseBridgePulse.exe`)

- New launcher prepares the ASB settings before the Tray starts (the Tray reads them only once):
  `AudioAssist=true`, `AutoDetectGames=true`, trigger/haptic flags, and an `ExcludedGames` list
  built from `Data/pulse_routes.json` plus the Flydigi official trigger table.
- Racing games that Flydigi Space Station supports (keyword match on the official table plus explicit
  overrides) and passthrough entries (e.g. online anti-cheat titles) are excluded, so the Tray never
  starts a community session for them; every other ASB-supported game is detected by the Tray itself
  and gets the virtual DualSense with audio assist.
- User exclusions and all other settings are preserved; the first write backs up
  `tray_settings.json` with its SHA-256 in the file name, later runs only touch the Pulse-managed
  exclusion entries and write nothing when nothing changed.
- `--background` waits on the bus without a window, `--configure` refreshes routing, `--shutdown`
  stops the Tray and bridge, `--install-task` / `--remove-task` manage the official service boot task.

### Community-mode cooperation

- The Tray now closes the Flydigi Space Station window gracefully (WM_CLOSE) right before a detected
  community session starts, instead of leaving two writers on the trigger channel. It is never
  terminated by PID, and the service keeps running for macros and back buttons.
- New `Local\ApexSenseBridge.Tray.Exit.v1` event lets a launcher or uninstaller exit the Tray through
  its normal shutdown path (stops the session, restores the controller, no forced kill).

### Version

- Numeric version and release label move to `1.2.0` / `1.2.0-pulse` across the engine, Tray, updater,
  Playnite extension and installer metadata.

## 1.1.0-pulse

ApexSenseBridge Pulse is the Audio Assist fork of [ApexSenseBridge 1.1.0](https://github.com/ReynArts/ApexSenseBridge).
Everything below is on top of upstream 1.1.0; upstream behaviour is unchanged unless noted.

### Audio Assist (new)

- **System-audio haptics for the APEX 5.** When the game itself sends no haptics, the bridge
  now listens to the sound of the foreground game process (Windows per-process loopback) and
  turns the low and mid bands into grip vibration: 30-140 Hz on the left side, 140-380 Hz on
  the right, fourth-order Butterworth bands, hysteresis, idle decay and recovery.
- **Adaptive trigger assist.** Holding L2/R2 while the audio envelope is above the threshold
  sends a vibration-style trigger effect; releasing, silence, zero gain or exit sends Normal.
  Native trigger effects always take priority and are released by their own rules.
- **Off by default.** `--audio-assist` turns it on, `--audio-assist-gain 0..200` scales it
  (default 100). The Tray passes the flag from its `AudioAssist` setting, which is off unless
  turned on. The APEX 6 Pro skips Audio Assist.
- **The audio path writes nothing to disk.** Capture object, DSP and synthetic feedback stay
  inside the bridge process; synthetic frames are marked so native diagnostic counters and
  armed state are not touched.

### Fork changes

- New `src/audio/AudioAssist.*`; synthetic-feedback support in `AdaptiveTriggerBridge`;
  `RumbleBridge::clearAudio`; CLI options `--audio-assist`, `--no-audio-assist`,
  `--audio-assist-gain`; Tray setting passthrough; new tests (`audio_assist`,
  `bridge_options`, Tray learning assertions).
- Release label `1.1.0-pulse`; binaries built from this fork are unsigned.

> Audio Assist was checked on one machine with Wuthering Waves and Stellar Blade. Other games
> and long sessions are not verified.

