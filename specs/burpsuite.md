# burpsuite

## Purpose

Make Burp Suite (AUR `burpsuite`, free edition) usable on COSMIC: show its
icon in the launcher and the dock, and make it start instead of closing right
away on the newest Arch JRE.

Three problems seen on the reference host with `burpsuite 2026.11.3-1`:

| # | Problem | Root cause | Fix |
|---|---------|------------|-----|
| 1 | No icon in the COSMIC launcher | The package `.desktop` uses `Icon=burpsuite` (`/usr/share/pixmaps/burpsuite.png`); COSMIC does not reliably look up icons in `/usr/share/pixmaps` | Absolute path in `Icon=` |
| 2 | The dock can show a generic Java icon | No `StartupWMClass` | `StartupWMClass=burp-StartBurp` |
| 3 | Burp starts and exits with no window | The default JRE is Java 27 (log: `Your JRE appears to be version 27.0.1.1`, then `Deleting temporary files`), which Burp does not support | `jre21-openjdk` and `JAVA_HOME` set only for Burp |

## Source of truth

The reference host. The package wrapper `/usr/bin/burpsuite` runs
`$JAVA_HOME/bin/java --add-opens=... -jar /usr/share/burpsuite/burpsuite.jar`;
with `JAVA_HOME` unset that is `/bin/java`, the system default. Running
`/usr/lib/jvm/java-21-openjdk/bin/java -jar /usr/share/burpsuite/burpsuite.jar`
keeps Burp open. The override ships as `files/burpsuite/burpsuite.desktop`:
the package entry with `Exec=env JAVA_HOME=/usr/lib/jvm/java-21-openjdk burpsuite`
(keeps the wrapper's `--add-opens` flags), an absolute `Icon=` and
`StartupWMClass=burp-StartBurp`.

## Files and packages touched

- `~/.local/share/applications/burpsuite.desktop` (installed, 0644; honors
  `XDG_DATA_HOME`). It shadows `/usr/share/applications/burpsuite.desktop`,
  and `yay` updates do not overwrite it. An existing hand-made copy is backed
  up (`.bak.<timestamp>`) and replaced. `update-desktop-database` runs on that
  directory only when the file changed.
- `jre21-openjdk` (official). The system default set by `archlinux-java` is
  not changed.
- Burp itself is not installed: the module is opt-in and skips with a message
  when `burpsuite` is not installed (`yay -S burpsuite`).

## Hardware detection

None.

## Idempotency check

`ensure_packages` installs only when `jre21-openjdk` is missing, and
`install_file` compares content. A second run reports nothing to change.

## Revert

```bash
rm ~/.local/share/applications/burpsuite.desktop
update-desktop-database ~/.local/share/applications
sudo pacman -Rns jre21-openjdk   # only if nothing else needs it
```

Restore a previous hand-made override from
`~/.local/share/applications/burpsuite.desktop.bak.<timestamp>` if wanted.

## Verification

- `./install.sh --only burpsuite --dry-run` reports nothing to change after
  applying.
- The Burp icon shows in the launcher (log out and back in if it does not).
- Starting Burp from the launcher opens its window instead of exiting.
- With Burp open, `xwininfo -root -tree | grep -iE 'burp|java|awt'`
  (`xorg-xwininfo`) shows the class `burp-StartBurp` in parentheses; if it
  shows another class, update `StartupWMClass=` in the shipped file. Not yet
  confirmed on the reference host.

## Notes

- Arch moves to the newest JRE quickly; pin Java apps per launcher with
  `env JAVA_HOME=...` instead of `archlinux-java set`.
- When pasting commands into a terminal, a `sudo` password prompt or a pacman
  `[Y/n]` prompt eats the lines pasted after it; run `sudo` commands on their
  own line.
