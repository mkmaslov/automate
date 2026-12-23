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
require_user normal
enforce_cmds git makepkg

make_temp_dir TEMP_DIR

PATH_YAY="${TEMP_DIR}/yay"
fetch_git "https://aur.archlinux.org/yay.git" "${PATH_YAY}"
( cd "${PATH_YAY}" && makepkg -si --noconfirm )

success 'Successfully installed "yay" - an AUR helper!'

#------------------------------------------------------------------------------
