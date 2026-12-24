#!/usr/bin/env bash
# tests/test-aura-restore.sh: the wallpaper supervisor restarts the player when
# the outputs change, never runs two and respects a manual stop. Uses a fake
# player with its own process name and a fake sysfs, so real wallpapers are
# never signalled.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
SUP=""
PLAYER="fakep$$"
cleanup() {
  [[ -n "$SUP" ]] && kill "$SUP" 2>/dev/null
  pkill -KILL -x "$PLAYER" 2>/dev/null
  rm -rf -- "$WORK"
}
trap cleanup EXIT

failures=0
check_cond() { # check_cond <description> <command...>
  local d="$1"
  shift
  if "$@"; then
    printf 'ok   - %s\n' "$d"
  else
    printf 'FAIL - %s\n' "$d"
    failures=$((failures + 1))
  fi
}

# Fake player: logs its arguments and stays alive. With $WORK/hang it ignores
# SIGTERM, like a player stuck without an output; with $WORK/crash it fails.
mkdir -p "$WORK/bin" "$WORK/run" "$WORK/drm/card1-DP-1" "$WORK/drm/card1-DP-3"
cat >"$WORK/bin/$PLAYER" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >>"$WORK/log"
[[ -e "$WORK/hang" ]] && trap '' TERM
[[ -e "$WORK/crash" ]] && echo "player diagnostic" && exit 1
while :; do sleep 0.05; done
EOF
chmod +x "$WORK/bin/$PLAYER"
: >"$WORK/run/wayland-9"
: >"$WORK/log"

HOME="$WORK/home"
export HOME
mkdir -p "$HOME/.config/aura" "$HOME/Videos"
: >"$HOME/Videos/a.mp4"
: >"$HOME/Videos/b.mp4"

config() { printf '%s\n' "$1" >"$HOME/.config/aura/config.json"; }
output() { # output <connector> <connected|disconnected> <enabled|disabled>
  printf '%s\n' "$2" >"$WORK/drm/card1-$1/status"
  printf '%s\n' "$3" >"$WORK/drm/card1-$1/enabled"
}
players() { pgrep -r D,R,S,T,t -x -c "$PLAYER"; }
starts() { wc -l <"$WORK/log"; }
wait_for() { # wait_for <command...>: up to 5 s
  local i
  for ((i = 0; i < 100; i++)); do
    "$@" && return 0
    sleep 0.05
  done
  return 1
}
players_are() { [[ "$(players)" == "$1" ]]; }
starts_are() { [[ "$(starts)" == "$1" ]]; }
last_has() { grep -qF -- "$1" <<<"$(tail -n1 "$WORK/log")"; }
start_sup() { # start_sup [event-command]
  env -u XDG_CONFIG_HOME XDG_RUNTIME_DIR="$WORK/run" WAYLAND_DISPLAY=wayland-9 \
    AURA_PLAYER_NAME="$PLAYER" AURA_PLAYER_BIN="$WORK/bin/$PLAYER" \
    AURA_APP_NAME="noapp$$" AURA_DRM_DIR="$WORK/drm" AURA_TICK=0.1 AURA_SETTLE=0.1 \
    AURA_KILL_WAIT=0.3 AURA_EVENT_CMD="${1:-false}" \
    bash "$REPO_ROOT/files/aura/aura-restore" 2>"$WORK/err" &
  SUP=$!
}
stop_all() {
  kill "$SUP" 2>/dev/null
  wait "$SUP" 2>/dev/null
  SUP=""
  pkill -KILL -x "$PLAYER" 2>/dev/null
  wait_for players_are 0
  : >"$WORK/log"
}

config '{"current":"'"$HOME"'/Videos/a.mp4","output":"*","mute":true,"volume":100,"hwdec":"auto-safe","scaling":{"*":"fill"}}'
output DP-1 connected enabled
output DP-3 disconnected disabled

start_sup
check_cond "starts the last wallpaper" wait_for starts_are 1
check_cond "wildcard target, socket and scaling" last_has "--panscan=1.0 --input-ipc-server=$WORK/run/aura/mpv_all.sock * $HOME/Videos/a.mp4"
check_cond "muted config disables audio" last_has "--no-audio"
no_hash() { ! grep -q "#" "$WORK/log"; }
check_cond "no option uses #, which mpv reads as a comment" no_hash

# Monitor input switched away: no output, nothing to restart yet.
output DP-1 disconnected disabled
sleep 0.5
check_cond "no restart while no output is connected" starts_are 1
: >"$WORK/hang"
output DP-3 connected enabled
check_cond "restarts when the monitor comes back on another connector" wait_for starts_are 2
rm -f "$WORK/hang"
check_cond "exactly one player afterwards" wait_for players_are 1

# A player that hangs without an output ignores SIGTERM and must still go.
output DP-3 connected disabled
check_cond "replaces a hung player" wait_for starts_are 3
check_cond "the hung player is gone" wait_for players_are 1

# Duplicate player (what the user saw as two Auras).
"$WORK/bin/$PLAYER" -o x "*" "$HOME/Videos/b.mp4" &
dup=$!
check_cond "a duplicate leaves one player" wait_for players_are 1
check_cond "the newest player is kept" kill -0 "$dup"

# Manual stop: stays stopped, also after an output change.
pkill -KILL -x "$PLAYER"
sleep 0.6
n="$(starts)"
output DP-3 connected enabled
sleep 0.6
check_cond "a manual stop is respected after an output change" starts_are "$n"
stop_all

# Only a clean exit or SIGTERM is a stop. A crashed player comes back.
start_sup
wait_for starts_are 1
sleep 0.3
pkill -KILL -x "$PLAYER"
check_cond "a crashed player is started again" wait_for starts_are 2
sleep 0.3
pkill -TERM -x "$PLAYER"
sleep 0.6
check_cond "a terminated player stays stopped" starts_are 2
stop_all

# Aura runs "mpvpaper -d" every few seconds to list the outputs: not a player.
"$WORK/bin/$PLAYER" -d "" &
probe=$!
wait_for starts_are 1
start_sup
check_cond "an output query does not stop the first start" wait_for starts_are 2
sleep 0.3
pkill -KILL -f "bin/$PLAYER -l"
check_cond "an output query does not hide a crash" wait_for starts_are 3
sleep 0.5
check_cond "an output query is never stopped" kill -0 "$probe"
stop_all

# A player that always fails is retried a few times, and again when the
# outputs change.
: >"$WORK/crash"
start_sup
check_cond "a failed first start is retried, with a limit" wait_for starts_are 6
sleep 0.6
check_cond "the limit holds" starts_are 6
check_cond "a failed player is logged" grep -q 'ended with status 1' "$WORK/err"
check_cond "the error of the player reaches the journal" grep -q "player diagnostic" "$WORK/err"
check_cond "giving up is logged" grep -q 'giving up' "$WORK/err"
rm -f "$WORK/crash"
output DP-3 connected disabled
check_cond "an output change tries again after giving up" wait_for starts_are 7
output DP-3 connected enabled
wait_for starts_are 8
stop_all

# Per-output: one crashed player comes back while the other keeps running.
output DP-1 connected enabled
config '{"current":"'"$HOME"'/Videos/a.mp4","output":"DP-1"}'
start_sup
wait_for players_are 2
sleep 0.3
pkill -KILL -n -x "$PLAYER"
sleep 0.5
check_cond "a crash on one output is recovered" wait_for players_are 2
stop_all
output DP-1 disconnected disabled
config '{"current":"'"$HOME"'/Videos/a.mp4","output":"*","mute":true}'

# The player dies together with the output: it comes back.
start_sup
wait_for starts_are 1
output DP-3 disconnected disabled
pkill -KILL -x "$PLAYER"
sleep 0.4
output DP-3 connected enabled
check_cond "a player that died with the output is started again" wait_for starts_are 2
stop_all

# A resident Aura does not reap its dead player: the zombie is not a player.
# exec leaves a parent that never waits for its child.
("$WORK/bin/$PLAYER" -o x "*" "$HOME/Videos/a.mp4" & exec sleep 30) &
zparent=$!
wait_for starts_are 1
start_sup
sleep 0.4
check_cond "adopts a player started by Aura" starts_are 1
output DP-3 connected disabled
check_cond "restarts next to a zombie" wait_for starts_are 2
output DP-3 connected enabled
wait_for starts_are 3
kill "$SUP"
wait "$SUP" 2>/dev/null
pkill -KILL -x "$PLAYER"
wait_for players_are 0
start_sup
check_cond "a zombie does not stop the first start" wait_for starts_are 4
kill "$zparent"
stop_all

# udev event without any visible sysfs difference (fast reconnect).
mkfifo "$WORK/ev"
start_sup "cat $WORK/ev"
exec 7>"$WORK/ev"
printf 'monitor will print the received events for:\n\n' >&7
wait_for starts_are 1
sleep 0.4
check_cond "the udevadm banner is not an event" starts_are 1
printf 'UDEV  [12.3] change   /devices/x/drm/card1 (drm)\n' >&7
check_cond "a drm event restarts the player" wait_for starts_are 2
exec 7>&-
sleep 0.4
check_cond "keeps polling after the event source ends" kill -0 "$SUP"
stop_all

# Per-output wallpapers.
output DP-1 connected enabled
config '{"current":"'"$HOME"'/Videos/a.mp4","output":"DP-1","mute":false,"volume":40,"wallpapers":{"DP-1":"'"$HOME"'/Videos/b.mp4"}}'
start_sup
check_cond "one player per connected output" wait_for players_are 2
check_cond "own wallpaper, volume and socket for DP-1" grep -qF -- "--volume=40 --input-ipc-server=$WORK/run/aura/mpv_DP-1.sock DP-1 $HOME/Videos/b.mp4" "$WORK/log"
check_cond "the other output falls back to current" grep -qF -- "mpv_DP-3.sock DP-3 $HOME/Videos/a.mp4" "$WORK/log"
sleep 0.4
check_cond "different outputs are not duplicates" players_are 2
"$WORK/bin/$PLAYER" -o x DP-1 "$HOME/Videos/a.mp4" &
newer=$!
sleep 0.05
"$WORK/bin/$PLAYER" -o x DP-3 "$HOME/Videos/a.mp4" &
newest=$!
sleep 0.5 # let the supervisor see four players, or the count passes too early
check_cond "per-output duplicates leave one player each" wait_for players_are 2
check_cond "the newer DP-1 player is kept" kill -0 "$newer"
check_cond "the newer DP-3 player is kept" kill -0 "$newest"
stop_all

# The compositor is gone: the supervisor ends instead of lingering.
start_sup
wait_for starts_are 2
rm -f "$WORK/run/wayland-9"
gone() { ! kill -0 "$SUP" 2>/dev/null; }
check_cond "exits when the compositor socket disappears" wait_for gone

if ((failures > 0)); then
  printf '%d check(s) failed\n' "$failures"
  exit 1
fi
printf 'all checks passed\n'
