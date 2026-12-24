# aura

## Purpose

Install Aura (the animated wallpaper manager for COSMIC) from its pinned
release and make the last wallpaper come back at every login. The old setup
used a hand-written start script that was launched from a COSMIC autostart
entry; it is replaced by one systemd user unit.

## Source of truth

- Aura v1.5.0, release tarball
  `https://github.com/antwny/aura/releases/download/v1.5.0/aura-v1.5.0-x86_64-linux.tar.gz`
  (plus its `.sha256`). It holds `aura`, a bundled `mpvpaper`, the desktop
  entry, an SVG icon, the metainfo and its own `install.sh`.
- Aura keeps the chosen wallpaper in `~/.config/aura/config.json` (keys used
  here: `current`, `output`, `autostart`). The unit reads that file, so the
  last wallpaper applied with Aura is the one restored.

How the reference machine got Aura: from this release tarball with the
upstream user install (`install.sh --user`). Evidence, comparing the
extracted tarball with the host files (sha256):

| File | Tarball | Host |
|------|---------|------|
| `aura` | `2b1c38f9...` | identical |
| `mpvpaper` | `640d0f35...` | identical |
| icon SVG | `96b6e2f8...` | identical |
| metainfo XML | `b6297f0a...` | identical |
| desktop entry | differs only by the `TryExec=`/`Exec=` lines, which the upstream installer rewrites to the absolute `~/.local/bin/aura` | same |

No package owns `aura` or `mpvpaper`; both live in `~/.local/bin`.

Captured data in this repository (`files/aura/`):

- `aura-restore`: bash script installed to `~/.local/bin/aura-restore`.
- `aura-restore.service`: systemd user unit.
- `aura-theme-sync`, `aura-theme-sync.service` and `aura-theme-sync.path`:
  theme sync script and its user units.

The wallpapers (`~/Pictures/Wallpapers/Aura/*.mp4`) are user data and are not
part of this repository; the module never touches `~/Pictures/Wallpapers`.

## Files and packages touched

- Official packages (only if missing): `mpv`, `ffmpeg`, `jq`, `curl`.
- Install step, only when `~/.local/bin/aura` is not executable (or
  `AURA_REINSTALL=1`), mirroring the upstream user install paths:
  - `~/.local/bin/aura` and `~/.local/bin/mpvpaper` (0755)
  - `~/.local/share/applications/io.github.antwny.aura.desktop` (0644, absolute
    `TryExec`/`Exec`, same rewrite as upstream)
  - `~/.local/share/icons/hicolor/scalable/apps/io.github.antwny.aura.svg`
  - `~/.local/share/metainfo/io.github.antwny.aura.metainfo.xml`
  - `update-desktop-database` and `gtk-update-icon-cache` run only when files
    were installed, and the icon cache only if one already exists.
  The tarball is downloaded to a `mktemp` directory, never piped to a shell,
  and the upstream `install.sh` is not run. The install fails with an error
  when the `.sha256` file is unavailable or does not match (upstream only
  warns).
- `~/.local/bin/aura-restore` (0755) and
  `~/.config/systemd/user/aura-restore.service` (0644).
- Unit enabled: `aura-restore.service` (`WantedBy=graphical-session.target`).
- Legacy cleanup (backed up to `<path>.bak.<timestamp>` first, then removed):
  - `~/.config/autostart/aura.desktop`
  - `~/.local/bin/aura-autostart.sh` (an older `aura-autostart.sh.bak` is left
    alone)
  - any other `~/.config/autostart/*.desktop` whose `Exec=` line contains
    `aura`, for example `io.github.antwny.aura.desktop` that Aura could write
    if its own autostart is turned on.
- Aura autostart guard: when `~/.config/aura/config.json` exists and
  `.autostart` is not `false`, it is set to `false` with `jq` (other keys and
  jq's formatting are kept; the file is backed up first).

## How the restore works

`aura-restore` runs for the whole session as `aura-restore.service`:

1. Waits up to 15 s for the Wayland socket (exit 1 on timeout, so the unit
   retries) and adopts a player that is already running. Otherwise it starts
   one with `.current`, or with the first media file by name (C locale) in
   `~/Pictures/Wallpapers/Aura`. Options (`scaling`, `mute`, `volume`, `hwdec`)
   and socket names match Aura v1.5.0, so Aura can keep controlling the player.
2. Watches the outputs: `udevadm monitor` for DRM events plus a look at
   `/sys/class/drm` every 3 s. After a change it waits 2 s and for a connected
   output, then replaces the player. This is needed because mpvpaper survives
   when its output is destroyed (monitor switched to another input) but never
   draws on the new one, and Aura does not restart it.
3. Stops players with SIGTERM and, after 1.5 s, SIGKILL: a leftover player
   must not end up next to a new one. Duplicates seen on two looks in a row are
   reduced to the newest.
   Zombies (Aura may not reap its dead player) and `mpvpaper -d` (Aura lists
   the outputs with it every 5 s) are not counted as players.
4. Starts a player again when one it started crashes, is killed with SIGKILL or
   fails at startup: up to 5 times, then it logs that it gives up until the
   outputs change. The count is cleared after about a minute without failures.
   The exit status of a player that Aura started cannot be read, so its
   disappearance counts as a stop.
5. Respects `aura stop` (clean exit or SIGTERM): with no player on two quiet looks in a row, later
   output changes do not start one.
6. Ends when the compositor socket disappears.

With `.output` set to `*` there is one player for all outputs; otherwise one
per connected output with `.wallpapers[output]`, falling back to
`.wallpapers["*"]` and `.current`.

## How the theme follows the wallpaper

Aura writes only the `accent` and `accent_button` keys. All other components
keep a copy of the old accent, which is why the login screen stayed purple.
`aura-theme-sync` (path unit on both `accent` keys, and once at login) copies
the accent to `focus` and `selected_text` everywhere and derives `accent_text`
(lighter or darker until it has 4:1 contrast, `None` when not needed). The
login screen reads these files each time it starts.

It also works around cosmic-comp 1.12.0, which compares a new theme with the
one loaded at session start: returning to exactly that theme is ignored and the
window outline keeps the previous color. Once per compositor the script flips
the invisible `link_button` `disabled` value between `#00000000` and
`#00000001`, so no later theme equals the first one. Upstream fixed this after
1.12.0; drop `marker_for` when that release is out.

## Why systemd and not a .desktop autostart

COSMIC's `~/.config/autostart` did not work reliably (see
`reference/portapapeles-cosmic.md`), and the old script had to `sleep 10` and
use `systemd-run` to cope with it. A user unit tied to
`graphical-session.target` starts at the right time, is supervised, logs to the
journal and is the same mechanism the clipboard and kitty modules use. Exactly
one mechanism starts the wallpaper: the legacy entries are removed and Aura's
own autostart is kept off (otherwise both would try to run).

## Prerequisite on a new machine

`~/.config/aura/config.json` is created by Aura on its first run. Apply a
wallpaper once with Aura (`aura apply <file>` or the GUI) so `current` is set;
until then the guard does nothing and the restore uses the fallback file.

## Variables

- `AURA_VERSION` (default `v1.5.0`): release tag to download. The tarball name
  is `aura-${AURA_VERSION}-x86_64-linux.tar.gz`.
- `AURA_REINSTALL=1`: reinstall even when `~/.local/bin/aura` exists (for
  example to change version, together with `AURA_VERSION`). Changed files are
  backed up first.

## Hardware detection

None. The release is x86_64 only; the module refuses to install on another
architecture. mpvpaper needs a Wayland compositor with layer-shell (COSMIC).

## Idempotency check

The install step is skipped when `~/.local/bin/aura` is executable (no
network). Files are compared byte for byte before install, the unit is only
enabled when not enabled yet, legacy files are removed only when present and
the config is only edited when `.autostart` is not `false`. A second run
reports "Nothing to change".

On the reference machine (mpvpaper already running from the old autostart):
the unit starts, adopts the running `mpvpaper` and stays active. The running
wallpaper is not restarted.

## Revert

```bash
systemctl --user disable --now aura-restore.service aura-theme-sync.path aura-theme-sync.service
rm ~/.config/systemd/user/aura-restore.service ~/.config/systemd/user/aura-theme-sync.{service,path}
rm ~/.local/bin/aura-restore ~/.local/bin/aura-theme-sync
systemctl --user daemon-reload
# Restore the old start mechanism from the backups (timestamps vary):
cp ~/.config/autostart/aura.desktop.bak.<timestamp> ~/.config/autostart/aura.desktop
cp ~/.local/bin/aura-autostart.sh.bak.<timestamp> ~/.local/bin/aura-autostart.sh
# Restore the Aura config if needed:
cp ~/.config/aura/config.json.bak.<timestamp> ~/.config/aura/config.json
```

Disabling the unit with `--now` stops mpvpaper when the unit owns it. To
remove Aura itself (optional): delete `~/.local/bin/aura`,
`~/.local/bin/mpvpaper`, the desktop entry, icon and metainfo listed above.
The wallpapers are never touched.

## Verification

- `./install.sh --only aura --dry-run` on a configured machine prints
  "Nothing to change".
- `systemctl --user is-enabled aura-restore.service` prints `enabled` and
  `systemctl --user status aura-restore` shows it active.
- Switch the monitor to another input and back: one wallpaper is playing again
  within about 10 s (`journalctl --user -u aura-restore` says why).
- Apply a different wallpaper with `aura apply <file>`, log out and in: it
  comes back.
- Rename the current file, log out and in: the first file by name in
  `~/Pictures/Wallpapers/Aura` is used and the journal says so
  (`journalctl --user -u aura-restore`).
- `jq .autostart ~/.config/aura/config.json` prints `false`.
