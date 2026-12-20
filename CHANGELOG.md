# Changelog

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

