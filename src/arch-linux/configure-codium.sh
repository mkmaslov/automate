#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Configure VSCodium. The package is installed by "configure-system.sh".
# It includes:
# - settings, keybindings and extensions
# - a desktop shortcut for remote development over SSH
#------------------------------------------------------------------------------

# BEGIN_SHARED
#------------------------------------------------------------------------------
# This is a placeholder replaced with "shared.sh" when bundling.
# The script fails if the template is run directly.
printf '\e[1;31mERROR: this is a template script, do NOT run this\e[0m\n' >&2
return 1 2>/dev/null || exit 1
#------------------------------------------------------------------------------
# END_SHARED

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

title "Configuring VSCodium ..."

# Verify that VSCodium and "zenity" (host prompt of the shortcut) are installed
enforce_cmds codium zenity

# Download settings and keybindings.
PATH_USER="${HOME}/.config/VSCodium/User"
mkdir -p "${PATH_USER}"
download "${URL_REPO}/lib/vscodium/settings.json" \
  "${PATH_USER}/settings.json"
download "${URL_REPO}/lib/vscodium/keybindings.json" \
  "${PATH_USER}/keybindings.json"

# Install extensions.
EXTENSIONS=(james-yu.latex-workshop ms-python.python ms-python.debugpy)
EXTENSIONS+=(ms-toolsai.jupyter ms-toolsai.jupyter-keymap)
EXTENSIONS+=(ms-toolsai.vscode-jupyter-cell-tags ms-toolsai.jupyter-renderers)
EXTENSIONS+=(jeanp413.open-remote-ssh)
EXTENSIONS+=(streetsidesoftware.code-spell-checker)
EXTENSIONS+=(streetsidesoftware.code-spell-checker-german)
for EXTENSION in "${EXTENSIONS[@]}"; do
  codium --install-extension "${EXTENSION}"
done

# Create a shortcut for remote development.
PATH_APPS="${HOME}/.local/share/applications"
mkdir -p "${PATH_APPS}"
download "${URL_REPO}/lib/vscodium/codium-remote.desktop" \
  "${PATH_APPS}/codium-remote.desktop"

success "Successfully configured VSCodium!"

#------------------------------------------------------------------------------
