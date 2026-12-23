#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script downloads Debian disk image and injects deployment scripts.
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

# Display a message
msg() { cprint 1 "$COLOR_OFF" "$*\n"; }

# Display a highlighted message
highlight() { cprint 1 "$WHITE" "$*\n"; }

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

enforce_cmds xorriso curl brew
# macOS ships LibreSSL, which cannot create SHA-512 password hashes
OPENSSL="$(brew --prefix openssl)/bin/openssl"
[[ -x "$OPENSSL" ]] || terminate 'Run: brew install openssl'
USAGE='-h <hostname> -u <username> -p <ssh-public-key-path>'
parse_args "h:VM_HOSTNAME u:VM_USER p:SSH_KEY_FILE" "$@"

[[ "$VM_HOSTNAME" =~ ^[a-z][a-z0-9-]*$ ]] || terminate 'Invalid hostname'
[[ "$VM_USER" =~ ^[a-z_][a-z0-9_-]*$ && "$VM_USER" != root ]] || terminate 'Invalid username'

SSH_PUBLIC_KEY="$(cat -- "$SSH_KEY_FILE")"
read -r KEY_TYPE KEY_DATA _ <<< "$SSH_PUBLIC_KEY"
[[ "$KEY_TYPE" == ssh-ed25519 && "$KEY_DATA" =~ ^[a-zA-Z0-9+/=]+$ ]] ||
  terminate 'Expected an ssh-ed25519 public key'

highlight 'Set password for user: root'
ROOT_HASH="$("$OPENSSL" passwd -6)"
highlight "Set password for user: $VM_USER"
USER_HASH="$("$OPENSSL" passwd -6)"

cd "$(dirname "$0")"

URL_ISO="https://cdimage.debian.org/debian-cd/current/arm64/iso-cd"
make_temp_dir PATH_TMP

sed \
  -e "s|HOSTNAME|$VM_HOSTNAME|g" \
  -e "s|USERNAME|$VM_USER|g" \
  -e "s|REPLACE_WITH_ROOT_PASSWORD_HASH|$ROOT_HASH|g" \
  -e "s|REPLACE_WITH_USER_PASSWORD_HASH|$USER_HASH|g" \
  -e "s|REPLACE_WITH_PUBLIC_KEY_DATA|$KEY_DATA|g" \
  deploy-debian-VM.cfg > "$PATH_TMP/preseed.cfg"

# Find and download the current netinst ISO.
ISO_NAME="$(curl -fsSL "$URL_ISO/SHA256SUMS" |
    awk '$2 ~ /^debian-[0-9.]+-arm64-netinst\.iso$/ { print $2; exit }')"
[[ -n "$ISO_NAME" ]] || terminate 'No arm64 netinst ISO found'
download "$URL_ISO/$ISO_NAME" "$PATH_TMP/$ISO_NAME"

# Make the default GRUB entry load preseed.cfg automatically.
xorriso -osirrox on -indev "$PATH_TMP/$ISO_NAME" \
  -extract /boot/grub/grub.cfg "$PATH_TMP/grub.cfg"
awk '
  /^[[:space:]]*linux[[:space:]]/ && /---/ {
    gsub(/[[:space:]]+console=[^[:space:]]+/, "")
    sub(/---/, "auto=true priority=critical preseed/file=/cdrom/preseed.cfg console=tty0 ---")
    found = 1
  }
  { print }
  END {
    if (!found) exit 1
    print "set default=0"
    print "set timeout=3"
  }
' "$PATH_TMP/grub.cfg" > "$PATH_TMP/grub-auto.cfg"

# Inject the preseed, provision script, and updated boot menu.
xorriso \
  -indev "$PATH_TMP/$ISO_NAME" \
  -outdev "$PATH_TMP/debian-auto.iso" \
  -map "$PATH_TMP/preseed.cfg" /preseed.cfg \
  -map deploy-debian-VM-docker.sh /provision.sh \
  -map "$PATH_TMP/grub-auto.cfg" /boot/grub/grub.cfg \
  -boot_image any replay \
  -compliance no_emul_toc \
  -padding included

mv -f "$PATH_TMP/debian-auto.iso" debian-auto.iso
success "Created ${PWD}/debian-auto.iso"

#------------------------------------------------------------------------------
