#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script installs rootless Docker for the specified user.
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

# Print the home directory of a user
get_home() {
  if command -v getent >/dev/null 2>&1; then
    getent passwd "$1" | cut -d: -f6
  else
    dscl . -read "/Users/$1" NFSHomeDirectory | cut -d' ' -f2-
  fi
}

# Detect the current operating system
detect_os() {
  case "$OSTYPE" in
    darwin*) printf '%s\n' macos ;;
    linux*)  . /etc/os-release; printf '%s\n' "$ID" ;;
  esac
}

# Terminate the script unless certain CLI tools are installed
enforce_cmds() {
  local CMD
  for CMD in "$@"; do
    command -v "$CMD" >/dev/null 2>&1 ||
      terminate "Missing required command: $CMD"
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

# Parse CLI arguments.
USAGE="-n USERNAME"
parse_args "n:USERNAME" "$@"

# The installation script should be run as a root user.
require_user root
# The Docker should be run as a non-root user.
[[ "$(id -u "$USERNAME")" -ne 0 ]] || terminate "Docker user must not be root"

# Install Docker and rootless dependencies.
case "$(detect_os)" in
  debian)
    # Install packages.
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y --no-install-recommends \
      docker.io docker-cli docker-buildx \
      rootlesskit uidmap dbus-user-session slirp4netns kmod
    # Create symlinks.
    for SCRIPT in dockerd-rootless.sh dockerd-rootless-setuptool.sh; do
      ln -sf "/usr/share/docker.io/contrib/$SCRIPT" "/usr/local/bin/$SCRIPT"
    done
    ;;
  arch)
    # Install packages.
    pacman -S --needed --noconfirm \
      docker docker-buildx rootlesskit \
      shadow dbus slirp4netns kmod curl ca-certificates
    # Download helpers matching the installed Docker version
    VERSION="$(dockerd --version | awk '{ gsub(/,/, "", $3); print $3 }')"
    # Release tags are "docker-v<version>" since Docker 29, "v<version>" before
    if [[ "${VERSION%%.*}" -ge 29 ]]; then TAG="docker-v${VERSION}"
    else TAG="v${VERSION}"; fi
    URL_DOCKER="https://raw.githubusercontent.com/moby/moby/${TAG}/contrib"
    for SCRIPT in dockerd-rootless.sh dockerd-rootless-setuptool.sh; do
      download "$URL_DOCKER/$SCRIPT" "/usr/local/bin/$SCRIPT"
      chmod 0755 "/usr/local/bin/$SCRIPT"
    done
    ;;
  *)
    terminate "Unsupported OS" ;;
esac

# dockerd-rootless.sh expects these symlinks:
ln -sf /usr/bin/docker /usr/local/bin/docker
ln -sf /usr/bin/rootlesskit /usr/local/bin/rootlesskit

# Load the module required by the rootless setup check on every boot.
printf '%s\n' ip_tables > /etc/modules-load.d/rootless-docker.conf

# Stop and disable system-wide Docker and containerd.
systemctl disable --now docker.service docker.socket containerd.service
systemctl mask docker.service docker.socket containerd.service

# Ensure there are enough subordinate UIDs and GIDs for the rootless Docker.
for id_kind in subuid subgid; do
  id_file="/etc/$id_kind"
  touch "$id_file"
  if ! awk -F: -v user="$USERNAME" \
    '$1 == user && $3 >= 65536 { found = 1 } END { exit !found }' "$id_file"; then
    range_start="$(awk -F: '
      BEGIN { n = 100000 }
      NF == 3 && $2 + $3 > n { n = $2 + $3 }
      END { printf "%.0f\n", n }
    ' "$id_file")"
    range_end="$((range_start + 65535))"
    if [[ "$id_kind" == subuid ]]; then
      usermod --add-subuids "$range_start-$range_end" "$USERNAME"
    else
      usermod --add-subgids "$range_start-$range_end" "$USERNAME"
    fi
  fi
done

# Load the module required by the rootless setup check.
modprobe ip_tables

# Start the user's services at boot, even without an interactive login.
USER_ID="$(id -u "$USERNAME")"
PATH_HOME="$(get_home "$USERNAME")"
loginctl enable-linger "$USERNAME"
systemctl start "user@$USER_ID.service"

# Install and start Docker as the normal user.
runuser -u "$USERNAME" -- env \
  PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  HOME="$PATH_HOME" \
  XDG_RUNTIME_DIR="/run/user/$USER_ID" \
  DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$USER_ID/bus" \
  bash -c '
    set -euo pipefail
    unset DOCKER_HOST DOCKER_CONTEXT
    dockerd-rootless-setuptool.sh install
    docker context use rootless
    systemctl --user enable --now docker.service
    docker info --format "{{json .SecurityOptions}}" | grep -F rootless
  '

success "Installed rootless Docker for user: ${USERNAME}"

#------------------------------------------------------------------------------
