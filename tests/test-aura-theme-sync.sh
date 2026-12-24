#!/usr/bin/env bash
# tests/test-aura-theme-sync.sh: the whole COSMIC theme follows the accent that
# Aura writes, and the cosmic-comp 1.12.0 workaround toggles once per
# compositor. Works on a copy of the shipped theme in a temporary home.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT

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

C="$WORK/cfg/cosmic"
D="$C/com.system76.CosmicTheme.Dark/v2"
L="$C/com.system76.CosmicTheme.Light/v2"
mkdir -p "$C" "$WORK/run"
cp -R "$REPO_ROOT"/files/cosmic/com.system76.CosmicTheme.{Dark,Light} "$C/"

accent() { # accent <hex6>: what Aura writes
  local f
  for f in "$D/accent" "$L/accent"; do
    sed -E -i "s/^( *base: \"#)[0-9A-Fa-f]{6}/\1$1/" "$f"
  done
}
sync() { # sync [compositor-id]
  XDG_CONFIG_HOME="$WORK/cfg" XDG_RUNTIME_DIR="$WORK/run" THEME_SYNC_DEBOUNCE=0 \
    THEME_SYNC_COMPOSITOR="${1-}" bash "$REPO_ROOT/files/aura/aura-theme-sync"
}
sum() { cat "$D"/* "$L"/* | cksum; }
nudge() { grep -o ' disabled: "#[0-9A-F]*"' "$D/link_button"; }

accent 8CB2A7
sync
none_left() { ! grep -rqi '6E22A8' "$D" --exclude=palette --exclude=accent --exclude=accent_button; }
check_cond "no purple left in the dark theme" none_left
check_cond "focus follows the accent" grep -q 'focus: "#8CB2A7FF"' "$D/background"
check_cond "selected_text follows the accent" grep -q 'selected_text: "#8CB2A7FF"' "$D/text_button"
check_cond "light theme follows too" grep -q 'focus: "#8CB2A7FF"' "$L/button"
check_cond "readable accent needs no accent_text (dark)" test "$(cat "$D/accent_text")" = None
check_cond "text button uses the accent" grep -q ' on: "#8CB2A7FF"' "$D/text_button"
check_cond "divider keeps its alpha" grep -q 'divider: "#8CB2A733"' "$D/text_button"
check_cond "link on_disabled is the half tone" grep -q 'on_disabled: "#46595480"' "$D/link_button"
check_cond "low contrast accent gets an accent_text (light)" grep -qE '^Some\("#[0-9A-F]{6}FF"\)$' "$L/accent_text"
check_cond "unrelated values are untouched" grep -q 'border: "#BEBEBEFF"' "$D/text_button"
no_temp() { [[ -z "$(find "$C" -name '.atomicwrite*')" ]]; }
check_cond "no temporary files left" no_temp

s="$(sum)"
m="$(stat -c %y "$D/background")"
sync
check_cond "second run changes nothing" test "$s" = "$(sum)"
check_cond "second run writes nothing" test "$m" = "$(stat -c %y "$D/background")"

accent 3D1060
sync
check_cond "dark accent gets a lighter accent_text (dark)" grep -qE '^Some\("#[0-9A-F]{6}FF"\)$' "$D/accent_text"
t="$(grep -oE '#[0-9A-F]{6}' "$D/accent_text")"
check_cond "text button uses accent_text" grep -q " on: \"${t}FF\"" "$D/text_button"

# cosmic-comp workaround: differs from the value the compositor started with,
# stays put during its lifetime, flips again for the next one.
check_cond "no compositor, no toggle" test "$(nudge)" = ' disabled: "#00000000"'
sync 100-1
check_cond "toggled for a running compositor" test "$(nudge)" = ' disabled: "#00000001"'
accent 8CB2A7
sync 100-1
check_cond "stable for the same compositor" test "$(nudge)" = ' disabled: "#00000001"'
sed -i 's/ disabled: "#00000001"/ disabled: "#00000000"/' "$D/link_button"
sync 100-1
check_cond "restored when a theme rebuild resets it" test "$(nudge)" = ' disabled: "#00000001"'
sync 200-5
check_cond "flips for the next compositor" test "$(nudge)" = ' disabled: "#00000000"'

# Broken or missing files are skipped.
printf 'garbage' >"$D/accent"
s="$(cat "$D/background")"
sync
check_cond "unparsable accent leaves the theme alone" test "$s" = "$(cat "$D/background")"
rm -r "$C"
check_cond "a missing theme is not an error" sync

# cosmic-settings must not reset these keys to the shipped purple.
seeded() {
  (
    HOME="$WORK/home2"
    export HOME DRY_RUN=0
    # shellcheck source=lib/common.sh
    source "$REPO_ROOT/lib/common.sh"
    # shellcheck source=modules/20-cosmic-settings.sh
    source "$REPO_ROOT/modules/20-cosmic-settings.sh"
    # shellcheck disable=SC2317,SC2329  # called by module_apply
    ensure_packages() { :; }
    # shellcheck disable=SC2317,SC2329
    run_sudo() { :; }
    # shellcheck disable=SC2317,SC2329
    run_sudo_may_fail() { :; }
    # shellcheck disable=SC2317,SC2329
    _cosmic_greeter_xkb_apply() { :; }
    local t="$HOME/.config/cosmic/com.system76.CosmicTheme.Dark/v2" k
    mkdir -p "$t"
    for k in button background accent_text gaps; do printf 'mine' >"$t/$k"; done
    module_apply >/dev/null 2>&1
    [[ "$(cat "$t/button" "$t/background" "$t/accent_text")" == minemineminE ||
      "$(cat "$t/button" "$t/background" "$t/accent_text")" == mineminemine ]] &&
      [[ "$(cat "$t/gaps")" != mine && -f "$t/text_button" ]]
  )
}
check_cond "cosmic-settings only seeds the keys the sync owns" seeded

if ((failures > 0)); then
  printf '%d check(s) failed\n' "$failures"
  exit 1
fi
printf 'all checks passed\n'
