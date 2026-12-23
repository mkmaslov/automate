#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates new non-admin user on MacOS.
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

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

# Display a failure message
fail() { cprint 2 "$RED" "$*\n"; }

# Display an error message
error() { cprint 2 "$RED" "ERROR: $*\n"; }

# Display an error and terminate the script
terminate() { error "$@"; exit 1; }

# Show script-specific usage and exit
usage() {
  [[ -n "${USAGE:-}" ]] || terminate "USAGE is not defined"
  fail "Usage: ${0##*/} $USAGE"
  exit 1
}

# Terminate the script unless it runs as root or as a normal user
# Argument: "root" or "normal"
require_user() {
  if [[ "$1" == root ]]; then
    [[ "$EUID" -eq 0 ]] || terminate "Run this script as root"
  else
    [[ "$EUID" -ne 0 ]] || terminate "Run this script as a normal user, not root"
  fi
}

#------------------------------------------------------------------------------
# Script-specific functions
#------------------------------------------------------------------------------

# Show usage instructions and exit
usage() { msg "Usage: ${0##*/} USERNAME \"Full Name\"" ; exit 1 ; }

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

USER="${1:-}"
FULLNAME="${2:-}"
SHELL="/bin/zsh"
PATH_HOME="/Users/$USER"
# Group ID = 20 (staff)
GROUP_ID="20"

require_user root
[[ -n "$USER" && -n "$FULLNAME" ]] || { usage ; }
[[ "$USER" =~ ^[a-z_][a-z0-9_-]*$ ]] || { error "Bad username: $USER" ; exit 1 ; }
# Verify if user with this username already exists
if dscl . -read "/Users/$USER" >/dev/null 2>&1; then
  error "User already exists: $USER" ; exit 0
fi

# Get UID
TARGET_UID="$(
  dscl . -list /Users UniqueID | awk '$2 >= 501 { print $2 }' | sort -n | tail -1
)"
TARGET_UID="${TARGET_UID:-500}"
TARGET_UID="$((TARGET_UID + 1))"

# Create user and set its password
dscl . -create "/Users/$USER"
dscl . -create "/Users/$USER" UserShell "$SHELL"
dscl . -create "/Users/$USER" RealName "$FULLNAME"
dscl . -create "/Users/$USER" UniqueID "$TARGET_UID"
dscl . -create "/Users/$USER" PrimaryGroupID "$GROUP_ID"
dscl . -create "/Users/$USER" NFSHomeDirectory "$PATH_HOME"
dscl . -create "/Users/$USER" IsHidden 1
echo "Set password for $USER:"
dscl . -passwd "/Users/$USER"

# Create home directory
createhomedir -c -u "$USER" >/dev/null
chown -R "$USER":staff "$PATH_HOME"

# Remove user from the admin group
dseditgroup -o edit -d "$USER" -t user admin >/dev/null 2>&1 || true

success "Created hidden non-admin CLI user: $USER"
id "$USER"
dseditgroup -o checkmember -m "$USER" admin

#------------------------------------------------------------------------------
