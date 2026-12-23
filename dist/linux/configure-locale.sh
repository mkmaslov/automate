#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script generates target locale on Arch Linux or Debian systems.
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

# Check required OPTION VALUE pairs after parsing
# Syntax: require_args -n "$NAME"
require_args() {
  while (( $# )); do
    [[ -n "$2" ]] || { error "Missing argument: $1"; usage; }
    shift 2
  done
}

# Parse command-line options, USAGE must be set (see "usage")
# Arguments: SPEC "$@", where SPEC is a list of options like "n:NAME d=DELETE":
#   x:VAR - option -x with a required value, stored in VAR
#   x=VAR - flag -x, VAR is set to true (false, if not given)
# Unknown options, missing values and extra arguments call "usage"
parse_args() {
  local OPTIND=1 SPEC="$1" ITEM OPT VAR OPTSTRING=""
  shift
  for ITEM in $SPEC; do
    OPTSTRING+="${ITEM:0:1}"
    if [[ "${ITEM:1:1}" == : ]]; then
      OPTSTRING+=":"
      printf -v "${ITEM:2}" ''
    else
      printf -v "${ITEM:2}" false
    fi
  done
  while getopts ":${OPTSTRING}" OPT; do
    case "$OPT" in
      :)  error "Missing value for -$OPTARG"; usage ;;
      \?) error "Unknown option: -$OPTARG"; usage ;;
    esac
    for ITEM in $SPEC; do [[ "${ITEM:0:1}" == "$OPT" ]] && break; done
    if [[ "${ITEM:1:1}" == : ]]; then
      printf -v "${ITEM:2}" '%s' "$OPTARG"
    else
      printf -v "${ITEM:2}" true
    fi
  done
  shift "$((OPTIND - 1))"
  [[ $# -eq 0 ]] || { error "Unexpected argument: $1"; usage; }
  for ITEM in $SPEC; do
    [[ "${ITEM:1:1}" == : ]] || continue
    VAR="${ITEM:2}"
    require_args "-${ITEM:0:1}" "${!VAR}"
  done
}

# Terminate the script unless certain CLI tools are installed
enforce_cmds() {
  local CMD
  for CMD in "$@"; do
    command -v "$CMD" >/dev/null 2>&1 ||
      terminate "Missing required command: $CMD"
  done
}

#------------------------------------------------------------------------------
# Script-specific functions
#------------------------------------------------------------------------------

# Enable target locale in locale.gen
enable_locale() {
  local file="/etc/locale.gen"
  [[ -f "$file" ]] || { error "$file not found"; exit 1; }
  if grep -Eq "^[[:space:]]*${LOCALE_GEN_ENTRY}$" "$file"; then
    :
  elif grep -Eq "^[[:space:]]*#[[:space:]]*${LOCALE_GEN_ENTRY}$" "$file"; then
    $SUDO sed -i "s|^[[:space:]]*#[[:space:]]*${LOCALE_GEN_ENTRY}$|${LOCALE_GEN_ENTRY}|" "$file"
  else
    echo "$LOCALE_GEN_ENTRY" | $SUDO tee -a "$file" >/dev/null
  fi
}

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

# Parse CLI arguments, exit if not specified
USAGE="-l LOCALE"
parse_args "l:LOCALE_SHORT" "$@"
LOCALE="${LOCALE_SHORT}.UTF-8"
LOCALE_GEN_ENTRY="${LOCALE} UTF-8"

# Use sudo, if user is not root
[[ $EUID -ne 0 ]] && SUDO=sudo || SUDO=

# Obtain OS data
[[ -r /etc/os-release ]] || \
  terminate "Cannot detect OS: /etc/os-release not found"
source /etc/os-release

# Generate locale
case "${ID,,}:${ID_LIKE:-}" in
  arch*:*|*:*arch*)
    enforce_cmds locale-gen
    enable_locale
    $SUDO locale-gen
    echo "LANG=${LOCALE}" | $SUDO tee /etc/locale.conf >/dev/null
    ;;
  debian*:*|ubuntu*:*|linuxmint*:*|pop*:*|*:*debian*)
    # Locale tools are in sbin, outside of a normal user's PATH
    export PATH="${PATH}:/usr/sbin"
    command -v locale-gen >/dev/null || \
      { $SUDO apt update; $SUDO apt install -y locales; }
    enable_locale
    $SUDO locale-gen
    if command -v update-locale >/dev/null; then
      $SUDO update-locale LANG="${LOCALE}"
    else
      echo "LANG=${LOCALE}" | $SUDO tee /etc/default/locale >/dev/null
    fi
    ;;
  *)
    error "Unsupported distribution: ID=${ID:-unknown} ID_LIKE=${ID_LIKE:-unknown}"
    exit 1
    ;;
esac

success "Locale generated!"

#------------------------------------------------------------------------------
