#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates a new Apple Container.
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

# Create a temporary directory, store its path in the variable named "$1" and
# remove the directory on exit. INT and TERM are trapped, so that the EXIT trap
# runs after them. No local variables here, as they could hide the output one.
make_temp_dir() {
  TEMP_DIRS+=("$(mktemp -d "${TMPDIR:-/tmp}/tmp.XXXXXX")")
  printf -v "$1" '%s' "${TEMP_DIRS[${#TEMP_DIRS[@]}-1]}"
  trap 'rm -rf -- "${TEMP_DIRS[@]}"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}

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
USAGE="-n NAME [-d]"
parse_args "n:NAME d=DELETE" "$@"

# Perform preliminary checks
[[ $NAME =~ ^[a-z][a-z0-9-]{0,39}$ ]] || terminate "bad container name"
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || terminate "Apple Silicon required"
version=$(sw_vers -productVersion)
[[ ${version%%.*} -ge 26 ]] || terminate "macOS 26+ required"
require_user normal
[[ -z ${SUDO_USER:-} ]] || terminate "run directly, without sudo"
command -v container >/dev/null || terminate "Apple Container required"

# Launch Apple Container
container system start
STATE="$HOME/.local/state/apple-container/$NAME"

# Delete the container if requested
if [[ $DELETE == true ]]; then
  { container inspect "$NAME" >/dev/null 2>&1; } && container delete --force "$NAME"
  rm -rf -- "$STATE"
  container image delete --force "localhost/apple-container-$NAME:latest"
  success "Container deleted!"
  exit 0
fi

{ container inspect "$NAME" >/dev/null 2>&1; } && terminate "container exists"
[[ ! -e $STATE ]] || terminate "state directory exists"

# Set file permissions, create temporary directory
umask 077
make_temp_dir CONTEXT

#------------------------------------------------------------------------------

# Create Docker context for container
cat > "$CONTEXT/Dockerfile" <<'DOCKERFILE'
FROM docker.io/library/debian:trixie-slim
# Match user IDs for access to the dedicated host-mounted state directory
ARG LOCAL_UID
ARG LOCAL_GID
# Create the container's unprivileged user
RUN groupadd --non-unique --gid "$LOCAL_GID" sandbox \
  && useradd --non-unique --uid "$LOCAL_UID" --gid sandbox \
    --create-home --shell /bin/bash sandbox
# Remove setuid/setgid permissions from executable files
RUN find / -xdev -type f -perm /6000 -exec chmod a-s {} +
# Container environment only
ENV HOME=/home/sandbox
ENV PATH=/home/sandbox/.local/bin:/usr/local/bin:/usr/bin:/bin
USER sandbox
WORKDIR /home/sandbox
CMD ["sleep", "infinity"]
DOCKERFILE

# Build container image from context
container build --tag "localhost/apple-container-$NAME:latest" \
  --build-arg "LOCAL_UID=$(id -u)" \
  --build-arg "LOCAL_GID=$(id -g)" "$CONTEXT"
container builder stop

mkdir -p "$STATE"

# Mount only this container's dedicated persistent home
container create --name "$NAME" --user "$(id -u):$(id -g)" \
  --cpus 4 --memory 4G \
  --mount "type=bind,source=$STATE,target=/home/sandbox" \
  --tmpfs /tmp:size=1G,mode=1777 \
  "localhost/apple-container-$NAME:latest"

success "Container created!"

#------------------------------------------------------------------------------
