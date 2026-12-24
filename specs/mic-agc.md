# mic-agc

## Purpose

Keep the system microphone at the level the user sets. Browsers and voice apps
(Google Meet, Discord, Zoom, Teams...) run an automatic gain control that moves
it.

## Source of truth

`files/mic-agc/20-block-mic-agc.conf`: a `pulse.rules` entry that applies the
`block-source-volume` quirk. The first version listed the apps to block and
broke when an app changed its binary name (Discord Canary is `DiscordCanary`),
so the rule now blocks every PulseAudio client except volume controls. The
`vesktop-mic` rule still works next to it but is no longer required.

## Files and packages touched

- `~/.config/pipewire/pipewire-pulse.conf.d/20-block-mic-agc.conf` (installed).
- Migration: the earlier hand-made `99-block-mic-agc.conf` in the same
  directory is backed up (`.bak.<timestamp>`, ignored by PipeWire because it
  does not end in `.conf`) and removed, so one rule file remains. Extra
  matches you added to the old file are preserved only in that backup.
- On a rule change, when the user PipeWire is running:
  `systemctl --user restart pipewire-pulse`. Otherwise the
  rule applies at the next login.
- No packages.

## Hardware detection

None. The rule matches `application.process.binary` with a negated regex.
Allowed: `pavucontrol`, `pavucontrol-qt`, `pactl`, `pacmd`, `pamixer`,
`pulsemixer`, `ncpamixer`, `python3` (pulsemixer runs under it), `plasmashell`,
`kded5`/`kded6` and `cosmic-*`. The COSMIC panel, COSMIC Settings and `wpctl`
use PipeWire directly, so the rule does not reach them. There is one volume,
stored by PipeWire, so all of them show the same value.

Limit: an app that uses the native PipeWire API to set the volume is not
covered. To allow another control, add its binary name to the list
(`pactl list clients | grep application.process.binary`).

## Idempotency check

`install_file` compares content and the migration only acts when the legacy
file exists. The audio stack restarts only when the rule file changed. A
second run reports nothing to change.

## Revert

```bash
rm ~/.config/pipewire/pipewire-pulse.conf.d/20-block-mic-agc.conf
systemctl --user restart pipewire-pulse
```

## Verification

- `./install.sh --only mic-agc --dry-run` reports nothing to change after
  applying.
- With a call open in the browser (for example Google Meet in Brave), while
  talking: `wpctl get-volume @DEFAULT_AUDIO_SOURCE@` stays at the value set in
  the applet (for example `Volume: 0.47`).
- `tests/test-mic-agc.sh` checks the rule on a private PipeWire instance.
- Only `pipewire-pulse` is restarted, so the COSMIC sound applet stays
  connected.
