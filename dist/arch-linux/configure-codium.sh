#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Configure VSCodium. The package is installed by "configure-system.sh".
# It includes:
# - settings, keybindings and extensions
# - a desktop shortcut for remote development over SSH
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

URL_REPO="https://raw.githubusercontent.com/mkmaslov/automate/main"

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
BLUE=$'\033[1;34m'
COLOR_OFF=$'\033[0m'

#══════════════════════════════════════════════════════════════════════════════
# FUNCTIONS
#══════════════════════════════════════════════════════════════════════════════

# Output text in a given color
cprint() {
  local FD="${1:-1}"
  local COLOR="${2:-}"
  local TEXT="${3:-}"
  # Use colors only if stdout/stderr is a terminal
  if [[ -t "$FD" ]]; then
    printf '%s%b%s' "$COLOR" "$TEXT" "$COLOR_OFF" >&"$FD"
  else
    printf '%b' "$TEXT" >&"$FD"
  fi
}

# Display a title
title() { cprint 1 "$BLUE" "$*\n"; }

# Display a message
msg() { cprint 1 "$COLOR_OFF" "$*\n"; }

# Display a success message
success() { cprint 1 "$GREEN" "$*\n"; }

# Display an error message
error() { cprint 2 "$RED" "ERROR: $*\n"; }

# Display an error and terminate the script
terminate() { error "$@"; exit 1; }

# Download a file using curl or wget, create its directory if needed
# The file is fetched into a temporary one first: AppArmor profiles may confine
# curl to /tmp and parts of $HOME (i.e. no shell rc files, no system paths).
# This also keeps an existing file intact if the download fails.
download() {
  local URL="$1" PATH_OUT="$2" TMP_OUT RC=0
  mkdir -p "$(dirname "$PATH_OUT")"
  command -v wget >/dev/null 2>&1 || enforce_cmds curl
  TMP_OUT="$(mktemp "${TMPDIR:-/tmp}/download.XXXXXX")"
  msg "Downloading ${PATH_OUT}"
  # "cat" keeps the mode and owner of an existing file, unlike "mv"
  {
    if command -v wget >/dev/null 2>&1; then
      wget -q --show-progress "$URL" -O "$TMP_OUT"
    else
      curl -fL --retry 3 --retry-delay 1 --progress-bar "$URL" -o "$TMP_OUT"
    fi && cat "$TMP_OUT" > "$PATH_OUT"
  } || RC=$?
  rm -f "$TMP_OUT"
  return "$RC"
}

# Terminate the script unless certain CLI tools are installed
enforce_cmds() {
  local CMD
  for CMD in "$@"; do
    command -v "$CMD" >/dev/null 2>&1 ||
      terminate "Missing required command: $CMD"
  done
}

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

title "Configuring VSCodium ..."

# Verify that VSCodium and "zenity" (host prompt of the shortcut) are installed
enforce_cmds codium zenity

# Download settings and keybindings.
PATH_USER="${HOME}/.config/VSCodium/User"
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
download "${URL_REPO}/lib/vscodium/codium-remote.desktop" \
  "${PATH_APPS}/codium-remote.desktop"

success "Successfully configured VSCodium!"

#------------------------------------------------------------------------------
