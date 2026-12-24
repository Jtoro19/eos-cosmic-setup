# Post-update regressions (Aura, theme color, microphone, cosmic-monitor)

## Objective

Fix what broke on the reference host after the December 2026 updates
(COSMIC 1.12, Discord Canary) and ship the fixes in the installer.

## Diagnosis (observed on the host)

| Symptom | Cause | Evidence |
|---------|-------|----------|
| Wallpaper gone, or two players, after switching the monitor input | `mpvpaper` survives the output being destroyed but never draws on the new one; nothing restarts it. Aura v1.5.0 only stops players on hotplug | Journal: `Destroying output DP-1`, then no frames until a manual change |
| Window outline keeps the old color with some wallpapers | cosmic-comp 1.12.0 compares a new theme with the one loaded at session start, so returning to that exact theme is ignored (fixed upstream after 1.12.0) | `#8CB2A7` ignored, `#8CB2A8` applied; `src/theme.rs` at `epoch-1.12.0` |
| Login screen always purple | Aura only rewrites `accent` and `accent_button`; every other component keeps `focus`/`selected_text`/`accent_text` from the shipped purple theme | `#6E22A8` in 17 key files |
| Microphone volume moves by itself | `mic-agc` was not applied on the host, and its list of apps misses `DiscordCanary` | `pipewire-pulse.conf.d` content; `launcher.conf` |
| cosmic-monitor | Already installed through the `cosmic` group, but README says it is excluded and the fallback list lacks it | `modules/06-desktop.sh`, `README.md` |

## Constraints

- No root, no changes to upstream binaries, Aura stays pinned at v1.5.0.
- TDD: on (user configuration). Runner: `tests/run-tests.sh`.
- Delivery: `single-pr` equivalent, one work-unit commit per task.
- Forecast: about 600 changed lines including tests and specs.

## Tasks

- [x] T1 aura: supervise the player across output changes
- [x] T2 aura: keep the whole theme in sync with the accent, work around cosmic-comp
- [x] T3 mic-agc: block every PulseAudio client except volume controls
- [x] T4 desktop: guarantee cosmic-monitor, fix README
- [x] T5 apply on the host and verify (the user confirmed the monitor input switch, login screen and microphone)

Route: tests were delegated; the writer was stopped by the user, so the parent
finished the implementation inline.

## Verification evidence

- RED on the previous code: `test-mic-agc.sh` and `test-desktop-packages.sh`.
  The two Aura tests cover new behavior and were first run against stubs or
  partial code.
- GREEN: `tests/run-tests.sh`, 8 files. shellcheck clean.
- Host (modules aura, mic-agc, kitty; second run changes nothing): outline
  follows `#FF0000`, `#8CB2A7`, `#3D5965`, `#8CB2A7`; no `#6E22A8` left in the
  dark theme; a client named `DiscordCanary` gets "Access denied"; `pactl` and
  `wpctl` show each other's changes.
- Not applied on the host: desktop (would run a full upgrade) and
  cosmic-settings (would overwrite settings changed since).
- Real mpvpaper with a simulated DRM event: the old player is replaced and the
  new one plays. This found a zombie left by Aura being counted as a player;
  fixed, with a regression test.

## Commits

- `4abbb90` fix(aura): survive monitor input switches and color the whole theme
- `7f57aed` fix(kitty): keep the accent watcher alive on quick wallpaper changes
- `1ea7670` fix(mic-agc): block every app except volume controls
- `c2d6537` fix(desktop): always install cosmic-monitor
- `094b16b` test(aura): check both surviving players and the option syntax
- `659727e` fix(aura): send player errors to the journal
- `17d6f34` fix(aura): address review follow-ups
- `ec4878f` fix(aura): bring back a player that crashes or fails to start

## Native review

- Base `4341a39`: one CRITICAL finding (a crashed player was taken for a manual
  stop), corrected in `ec4878f`, then approved.
- Each follow-up commit was reviewed on its own and approved. The last one had
  no findings.
- While checking the correction, two more causes of a missing wallpaper were
  found on the host: `mpvpaper -d` queries from Aura counted as a player, and
  player errors were discarded.

## Next step

None. When cosmic-comp ships the theme fix, remove `marker_for` from
`aura-theme-sync`.
