#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script installs dependencies and deploys Codex inside an Apple Container.
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
WHITE=$'\033[1;37m'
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

# Display a status line without a newline
status() { cprint 1 "$WHITE" "$*"; }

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

# Terminate the script unless it runs as root or as a normal user
# Argument: "root" or "normal"
require_user() {
  if [[ "$1" == root ]]; then
    [[ "$EUID" -eq 0 ]] || terminate "Run this script as root"
  else
    [[ "$EUID" -ne 0 ]] || terminate "Run this script as a normal user, not root"
  fi
}

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

# Parse script arguments
USAGE="-n NAME"
parse_args "n:NAME" "$@"

# Perform preliminary checks
[[ $NAME =~ ^[a-z][a-z0-9-]{0,39}$ ]] || terminate "bad container name"
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || terminate "Apple Silicon required"
require_user normal
[[ -z ${SUDO_USER:-} ]] || terminate "run directly, without sudo"
command -v container >/dev/null || terminate "Apple Container required"

# Launch Apple Container and perform checks
container system start
{ container inspect "$NAME" >/dev/null 2>&1; } || terminate "container not found"
RUNNING=$(container list --quiet)
if printf '%s\n' "$RUNNING" | grep -Fxq -- "$NAME"; then
  terminate "container is running"
fi

# Stop the container on completion or failure
trap 'container stop "$NAME" >/dev/null 2>&1 || true' EXIT
container start "$NAME" >/dev/null

#------------------------------------------------------------------------------

# Install system dependencies as root inside the container
container exec --interactive --user 0:0 "$NAME" sh -eu <<'SH'
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends ca-certificates nodejs npm
rm -rf /var/lib/apt/lists/*
# Remove setuid/setgid permissions potentially introduced by installed packages
find / -xdev -type f -perm /6000 -exec chmod a-s {} +
SH

# Install Codex as the container's unprivileged user
container exec --interactive "$NAME" sh -eu <<'SH'
umask 077
mkdir -p "$HOME/.local" "$HOME/.codex"
npm install --global --prefix "$HOME/.local" @openai/codex
# Preserve existing configuration when redeploying
if [ ! -e "$HOME/.codex/config.toml" ]; then
  cat > "$HOME/.codex/config.toml" <<'TOML'
cli_auth_credentials_store = "file"
sandbox_mode = "workspace-write"
approval_policy = "on-request"
[sandbox_workspace_write]
network_access = true
TOML
fi
codex --version
SH

# Authenticate using the host browser; credentials persist in container home
if ! container exec "$NAME" codex login status >/dev/null 2>&1; then
  container exec --interactive --tty "$NAME" \
    sh -eu -c 'umask 077; exec codex login --device-auth'
fi

success "Codex deployment done!"

#------------------------------------------------------------------------------
