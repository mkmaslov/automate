#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install yay, an Arch User Repository (AUR) helper.
#------------------------------------------------------------------------------

# BEGIN_SHARED
#------------------------------------------------------------------------------
# This is a placeholder replaced with "shared.sh" when bundling.
# The script fails if the template is run directly.
printf '\e[1;31mERROR: this is a template script, do NOT run this\e[0m\n' >&2
return 1 2>/dev/null || exit 1
#------------------------------------------------------------------------------
# END_SHARED

#════════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#════════════════════════════════════════════════════════════════════════════════

title 'Installing "yay" - an AUR helper...'

[[ "$(detect_os)" == arch ]] || terminate "This installer requires Arch Linux"
[[ "$(id -u)" -ne 0 ]] || terminate "Run this script as a normal user, not root"
enforce_cmds git makepkg || exit 1

TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/yay-install.XXXXXX")"
cleanup() {
  local EXIT_CODE=$?
  trap - EXIT
  rm -rf -- "${TEMP_DIR}"
  exit "${EXIT_CODE}"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

PATH_YAY="${TEMP_DIR}/yay"
fetch_git "https://aur.archlinux.org/yay.git" "${PATH_YAY}"
( cd "${PATH_YAY}" && makepkg -si --noconfirm )

success 'Successfully installed "yay" - an AUR helper!'

#------------------------------------------------------------------------------
