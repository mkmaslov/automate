#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script installs and configures ClamAV antivirus.
# Usage: -n USERNAME (the user whose files are excluded from scanning)
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

URL_REPO="https://raw.githubusercontent.com/mkmaslov/automate/main"

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
BLUE=$'\033[1;34m'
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

# Display a title
title() { cprint 1 "$BLUE" "$*\n"; }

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

# Parse CLI arguments.
USAGE="-n USERNAME"
parse_args "n:USERNAME" "$@"
PATH_HOME="$(get_home "$USERNAME")"

title "Installing ClamAV antivirus..."
highlight "You may be prompted for a sudo password. (required to use pacman)"
sudo pacman -S --needed --noconfirm clamav

make_temp_dir PATH_TMP

# Replace a pattern in a config file
msed() { sudo sed -i "s,$2,$3,g" "$1"; }

# Edit ClamAV settings
CONF="/etc/clamav/clamd.conf"
for OPTION in ExtendedDetectionInfo "MaxDirectoryRecursion 20" \
  AlertBrokenExecutables AlertEncrypted AlertEncryptedArchive \
  AlertEncryptedDoc AlertOLE2Macros AlertPartitionIntersection \
  OnAccessExcludeUname; do
  msed "$CONF" "^#$OPTION" "$OPTION"
done
msed "$CONF" "^#OnAccessMaxFileSize 10M" "OnAccessMaxFileSize 50M"
msed "$CONF" '^#OnAccessIncludePath /home$' "OnAccessIncludePath /home"

# More hardening, if needed: 
# DetectPUA, AlertBrokenMedia, OnAccessExtraScanning, OnAccessPrevention

# Add folders to ClamAV exclude path
EXCLUDES="OnAccessExcludePath ${PATH_HOME}/.mozilla/firefox/\n"
EXCLUDES+="OnAccessExcludePath ${PATH_HOME}/.cache/mozilla/firefox/\n"
EXCLUDES+="OnAccessExcludePath ${PATH_HOME}/.config/libreoffice/4/user/basic/\n"
EXCLUDES+="OnAccessExcludePath ${PATH_HOME}/.seafile/Seafile/.seafile-data"
awk -v marker='^#?OnAccessExcludePath' -v add="$EXCLUDES" \
  '{print} !i && $0 ~ marker {print add; i=1}' "$CONF" > "${PATH_TMP}/clamd.conf"
# Unlike "mv", "cp" keeps the owner and mode of the config file
sudo cp -- "${PATH_TMP}/clamd.conf" "$CONF"

# Send a desktop notification, when a virus is found
msed "$CONF" "^#VirusEvent /opt/send_virus_alert_sms.sh" \
  "VirusEvent /etc/clamav/virus-event.sh"
echo "clamav ALL = (ALL) NOPASSWD: SETENV: /usr/bin/notify-send" |
  sudo tee /etc/sudoers.d/clamav >/dev/null
download "${URL_REPO}/lib/clamav/virus-event.sh" "${PATH_TMP}/virus-event.sh"
sudo install -m 0755 -o root -g root \
  "${PATH_TMP}/virus-event.sh" /etc/clamav/virus-event.sh

# Pass file descriptors to clamd, so that it can read users' files
PATH_DROPIN="/etc/systemd/system/clamav-clamonacc.service.d"
sudo mkdir -p "$PATH_DROPIN"
sudo tee "${PATH_DROPIN}/override.conf" >/dev/null <<EOF
[Service]
ExecStart=
ExecStart=/usr/sbin/clamonacc -F --fdpass --log=/var/log/clamav/clamonacc.log
EOF

# Enable automatic updates of virus definitions
msed /etc/clamav/freshclam.conf "^#LogTime yes" "LogTime yes"
msed /etc/clamav/freshclam.conf "^#Checks 24" "Checks 24"
sudo touch /var/log/clamav/freshclam.log
sudo chmod 600 /var/log/clamav/freshclam.log
sudo chown clamav /var/log/clamav/freshclam.log
# The running updater locks the log file
sudo systemctl stop clamav-freshclam.service
sudo freshclam

# Enable services
sudo systemctl daemon-reload
sudo systemctl enable --now clamav-freshclam.service \
  clamav-daemon.service clamav-clamonacc.service

success "Successfully installed ClamAV!"

#------------------------------------------------------------------------------
