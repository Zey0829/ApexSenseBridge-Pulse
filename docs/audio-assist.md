# Audio Assist

Audio Assist makes the APEX 5 grip rumble and triggers react to the game's **sound** when the
game itself sends no haptics. It is part of ApexSenseBridge Pulse (release label `1.2.1-pulse`) and is off by
default.

## What it does

| Output | How it is driven |
|---|---|
| Grip haptics | Left side follows the 30-140 Hz band of the game's audio, right side the 140-380 Hz band |
| Adaptive triggers | While L2/R2 is held above 30 % and the audio envelope is open, a vibration-style trigger effect is sent; it goes back to Normal on release, silence, zero gain or exit |

Native haptics and native trigger effects always win. When a game sends its own rumble or
trigger effect, Audio Assist steps back until that native effect stops refreshing.

## What it listens to

Windows per-process loopback (`VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK`, 48 kHz stereo 16-bit) on
the foreground game process and its children. The foreground window decides which process is
captured. Launchers and desktop apps are ignored, so a launcher sitting at the front does not
capture anything:

- shell and system processes, Explorer, Notepad, Calculator
- browsers, chat clients
- Steam, SteamWebHelper, Playnite, Epic, EA, Origin, GOG Galaxy, Ubisoft Connect, Battle.net,
  Riot and Wallpaper Engine
- this bridge, VIIPER and the Flydigi Space Station

Switching the foreground to another game tears the old capture down and builds a new one. A
capture failure is retried with a 0.5 s to 4 s backoff and never crashes the bridge.

## DSP in short

- Two bands: 30-140 Hz and 140-380 Hz, each a 4th-order Butterworth band-pass built from two
  RBJ stages (Q = 0.707).
- Fast envelope with 7 ms attack and 55 ms release; a 500 ms slow floor sets the gate.
- Gate opens at 1.55 and closes at 0.70 (hysteresis) over a noise floor of 0.012; sensitivity 2.5.
- After 4 s below the gate the output fades to 15 % with a 0.25 s time constant and comes back
  over 0.35 s when sound returns, so quiet scenes do not buzz.
- Everything is pure code over the sample stream: no files, no network, no extra processes.

## Options

| Flag | Default | Meaning |
|---|---|---|
| `--audio-assist` / `--no-audio-assist` | off | Turn system-audio haptics on or off; the later flag wins |
| `--audio-assist-gain 0..200` | 100 | Scale the synthetic grip and trigger strength in percent |

The Tray has a matching `AudioAssist` setting in
`%LOCALAPPDATA%\ApexSenseBridge\tray_settings.json` and passes one of the two flags on every
start. The APEX 6 Pro skips Audio Assist, because it already has native haptic actuators.

The audio path writes nothing to disk. Synthetic feedback frames carry a `synthetic` marker so
native diagnostic counters, armed trigger state and the trigger persistence rules are not
touched.

## Verified and not verified

Verified on Windows 10 19045 with an APEX 5, in Wuthering Waves and Stellar Blade, through the
Tray: capture started on the game process, grip haptics and adaptive triggers worked, and the
bridge shut down cleanly on game exit.

Not verified: other games, the APEX 4, long sessions, and whether the band split feels right in
every genre. Tune `--audio-assist-gain` first if the rumble is too strong or too weak.
