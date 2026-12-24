#!/usr/bin/env bash
# tests/test-desktop-packages.sh: cosmic-monitor is always installed, even when
# the cosmic group cannot be read. Nothing is installed: pacman is faked.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# requested <group members...>: packages the desktop module asks for.
requested() {
  local -a members=("$@")
  (
    # shellcheck source=lib/common.sh
    source "$REPO_ROOT/lib/common.sh"
    # shellcheck source=modules/06-desktop.sh
    source "$REPO_ROOT/modules/06-desktop.sh"
    # shellcheck disable=SC2317,SC2329  # called by module_apply
    pacman() { ((${#members[@]})) && printf '%s\n' "${members[@]}"; }
    # shellcheck disable=SC2317,SC2329
    pkg_installed() { return 0; }
    # shellcheck disable=SC2317,SC2329
    ensure_packages() { printf 'PKG %s\n' "$@"; }
    # shellcheck disable=SC2317,SC2329
    run_sudo() { :; }
    module_apply 2>/dev/null
  )
}

failures=0
for case in "group unreadable:" "group readable:cosmic-comp cosmic-monitor cosmic-osk"; do
  read -ra members <<<"${case#*:}"
  if grep -qx 'PKG cosmic-monitor' <<<"$(requested "${members[@]}")"; then
    printf 'ok   - cosmic-monitor is installed (%s)\n' "${case%%:*}"
  else
    printf 'FAIL - cosmic-monitor is installed (%s)\n' "${case%%:*}"
    failures=1
  fi
done
exit "$failures"
