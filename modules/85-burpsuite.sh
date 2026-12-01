#!/usr/bin/env bash
# modules/85-burpsuite.sh: Burp Suite launcher icon and Java 21 runtime on COSMIC.

# shellcheck disable=SC2034  # metadata is read by install.sh
MODULE_NAME="burpsuite"
# shellcheck disable=SC2034
MODULE_DESC="Burp Suite: launcher icon, dock matching and Java 21 runtime (user .desktop override)"
# shellcheck disable=SC2034
MODULE_OPTIN=1
# shellcheck disable=SC2034
MODULE_DEPS=""

module_apply() {
  local apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
  local before

  if ! pkg_installed burpsuite; then
    log_info "Burp Suite is not installed; skipping burpsuite"
    return 0
  fi

  # Burp exits at startup on the newest JRE; the launcher pins Java 21 and
  # leaves the system default (archlinux-java) alone.
  ensure_packages jre21-openjdk

  before=$CHANGES
  install_file "$REPO_ROOT/files/burpsuite/burpsuite.desktop" "$apps/burpsuite.desktop" 0644 || return 1

  if ((CHANGES != before)) && command -v update-desktop-database >/dev/null 2>&1; then
    run_may_fail update-desktop-database "$apps" || true
  fi
  return 0
}
