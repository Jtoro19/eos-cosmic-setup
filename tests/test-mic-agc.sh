#!/usr/bin/env bash
# tests/test-mic-agc.sh: only volume control tools may move a microphone.
# Runs a private PipeWire with its own runtime directory and a virtual
# microphone; the user's audio session is never touched.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
for c in pipewire pipewire-pulse pactl pw-cli; do
  if ! command -v "$c" >/dev/null 2>&1; then
    printf 'skip - %s is not installed\n' "$c"
    exit 0
  fi
done

WORK="$(mktemp -d)"
pids=()
cleanup() {
  ((${#pids[@]})) && kill "${pids[@]}" 2>/dev/null
  wait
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

mkdir -p "$WORK/run" "$WORK/bin" "$WORK/cfg/pipewire/pipewire-pulse.conf.d"
chmod 700 "$WORK/run"
cp "$REPO_ROOT/files/mic-agc/20-block-mic-agc.conf" "$WORK/cfg/pipewire/pipewire-pulse.conf.d/"
export XDG_RUNTIME_DIR="$WORK/run" XDG_CONFIG_HOME="$WORK/cfg" XDG_STATE_HOME="$WORK/state"
export PULSE_SERVER="unix:$WORK/run/pulse/native" DBUS_SESSION_BUS_ADDRESS="disabled:"
unset PIPEWIRE_REMOTE PIPEWIRE_RUNTIME_DIR PULSE_RUNTIME_PATH

wait_socket() {
  local i
  for ((i = 0; i < 50; i++)); do
    [[ -S "$1" ]] && return 0
    sleep 0.1
  done
  return 1
}
pipewire >"$WORK/pw.log" 2>&1 &
pids+=("$!")
wait_socket "$WORK/run/pipewire-0" || { printf 'skip - private pipewire did not start\n'; exit 0; }
pipewire-pulse >"$WORK/pulse.log" 2>&1 &
pids+=("$!")
wait_socket "$WORK/run/pulse/native" || { printf 'skip - private pipewire-pulse did not start\n'; exit 0; }
pw-cli create-node adapter '{ factory.name=support.null-audio-sink node.name=testmic media.class=Audio/Source/Virtual object.linger=true audio.position=[MONO] }' >/dev/null 2>&1
for ((i = 0; i < 30; i++)); do
  pactl get-source-volume testmic >/dev/null 2>&1 && break
  sleep 0.1
done

volume() { LC_ALL=C pactl get-source-volume testmic | grep -oE '[0-9]+%' | head -n1; }
# as <binary-name> <percent>: set the volume from a client with that name.
as() {
  [[ -e "$WORK/bin/$1" ]] || cp "$(command -v pactl)" "$WORK/bin/$1"
  "$WORK/bin/$1" set-source-volume testmic "$2" >/dev/null 2>&1
}

pactl set-source-volume testmic 90%
check_cond "pactl sets the volume" test "$(volume)" = 90%
for app in DiscordCanary Discord vesktop brave electron44 firefox some-future-app; do
  as "$app" 30%
  check_cond "$app cannot move it" test "$(volume)" = 90%
done
PULSE_PROP='application.process.binary=""' pactl set-source-volume testmic 30% >/dev/null 2>&1
check_cond "a client without a binary name cannot move it" test "$(volume)" = 90%
for app in pavucontrol pamixer python3.14 cosmic-settings; do
  as "$app" 70%
  check_cond "$app can move it" test "$(volume)" = 70%
  pactl set-source-volume testmic 90%
done

if ((failures > 0)); then
  printf '%d check(s) failed\n' "$failures"
  exit 1
fi
printf 'all checks passed\n'
