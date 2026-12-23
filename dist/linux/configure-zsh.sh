#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script configures zsh shell.
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

URL_REPO="https://raw.githubusercontent.com/mkmaslov/automate/main"

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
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

# Pull or clone a repository
fetch_git() {
  local REMOTE="$1" DESTINATION="$2"
  enforce_cmds git
  if [[ -d "${DESTINATION}/.git" ]]; then
    git -C "${DESTINATION}" pull --ff-only
  else
    git clone "${REMOTE}" "${DESTINATION}"
  fi
}

# Print the home directory of a user
get_home() {
  if command -v getent >/dev/null 2>&1; then
    getent passwd "$1" | cut -d: -f6
  else
    dscl . -read "/Users/$1" NFSHomeDirectory | cut -d' ' -f2-
  fi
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

# Verify that required packages are installed
enforce_cmds zsh git

# Obtain information about the user
USERNAME="$(id -un)"
GROUP_NAME="$(id -gn "${USERNAME}")"
PATH_HOME="$(get_home "$USERNAME")"

# Works on Linux and MacOS
if [[ "${OSTYPE}" == darwin* ]]; then
  PATH_PLUGINS="${HOME}/.zsh/plugins"
else
  PATH_PLUGINS="${PATH_HOME}/.local/share/zsh/plugins"
fi
PATH_ZSHRC="${PATH_HOME}/.zshrc"
PATH_BASHRC="${PATH_HOME}/.bashrc"

# Create plugins folder
install -d -m 0755 -o "${USERNAME}" -g "${GROUP_NAME}" "${PATH_PLUGINS}"

# Download plugins
URL_PLUGIN_SUGGESTIONS="https://github.com/zsh-users/zsh-autosuggestions.git"
URL_PLUGIN_SYNTAX="https://github.com/zsh-users/zsh-syntax-highlighting.git"
fetch_git "${URL_PLUGIN_SUGGESTIONS}" "${PATH_PLUGINS}/zsh-autosuggestions"
fetch_git "${URL_PLUGIN_SYNTAX}" "${PATH_PLUGINS}/zsh-syntax-highlighting"

# Download dotfiles
URL_ZSHRC="${URL_REPO}/lib/dotfiles/.zshrc"
URL_BASHRC="${URL_REPO}/lib/dotfiles/.bashrc"
download "${URL_ZSHRC}" "${PATH_ZSHRC}"
download "${URL_BASHRC}" "${PATH_BASHRC}"
chown "${USERNAME}:${GROUP_NAME}" "${PATH_ZSHRC}" "${PATH_BASHRC}"

success "Configured zsh for user: ${USERNAME}"

#------------------------------------------------------------------------------
