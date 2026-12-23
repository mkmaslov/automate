#!/usr/bin/env bash
set -Eeuo pipefail

# -----------------------------------------------------------------------------
# This script performs the system-wide part of Arch Linux configuration.
# It requires sudo, and is run by "configure.sh" as the admin user.
# Usage: -n USERNAME [-s] [-l] [-c] [-v] [-d]
# - -n: the normal user, who is configured by "configure.sh"
# - -s: install Seafile client
# - -l: install Inkscape
# - -c: install ClamAV antivirus
# - -v: install virtualization stack
# - -d: install rootless Docker for the normal user
# The configuration includes:
# - system and AUR packages (including the "yay" helper)
# - system-wide settings
# - vim and nvim configuration for the admin and root users
# -----------------------------------------------------------------------------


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

# Download a script from "dist/" of the repository and run it
# Arguments: PATH [ARGS...]. Use "RUN_AS=sudo run_remote ..." to run with sudo
run_remote() {
  local SCRIPT="$1" DIR
  shift
  make_temp_dir DIR
  download "${URL_REPO}/dist/${SCRIPT}" "${DIR}/${SCRIPT##*/}"
  ${RUN_AS:-} bash "${DIR}/${SCRIPT##*/}" "$@"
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

# -----------------------------------------------------------------------------
# Main body of the script
# -----------------------------------------------------------------------------

# Parse CLI arguments.
USAGE="-n USERNAME [-s] [-l] [-c] [-v] [-d]"
parse_args "n:USERNAME s=SEAFILE l=INKSCAPE c=CLAMAV v=VIRTUALIZATION d=DOCKER" \
  "$@"

# Create and automatically clean up a temporary folder.
make_temp_dir TEMP_DIR
cd "${TEMP_DIR}"

# -----------------------------------------------------------------------------
# Install software.
# -----------------------------------------------------------------------------

title "Installing software ..."
highlight "You may be prompted for a sudo password. (required to use pacman)"
sudo pacman -Syu --noconfirm
PKGS=()
# File system management tools.
PKGS+=(exfatprogs dosfstools)
# Webcam viewing.
PKGS+=(guvcview)
# Check spelling.
PKGS+=(hunspell hunspell-en_us hunspell-de)
# GUI libraries/tools.
PKGS+=(xorg-xeyes qt5-wayland qt6-wayland)
# Markdown rendering.
PKGS+=(cmark-gfm)
# GNOME applications and extensions.
PKGS+=(gnome-tweaks gnome-software gnome-themes-extra)
PKGS+=(gnome-shell-extensions gnome-shell-extension-appindicator)
PKGS+=(gnome-shell-extension-dash-to-panel)
PKGS+=(libheif gnome-disk-utility gvfs-mtp gvfs-gphoto2)
# iPhone access.
PKGS+=(gvfs-afc ifuse)
# OpenVPN support in NetworkManager.
PKGS+=(networkmanager-openvpn)
# Command-line tools.
PKGS+=(android-tools hcloud imagemagick mkcert veracrypt)
# Host prompt of the VSCodium remote shortcut.
PKGS+=(zenity)
# Inkscape and dependencies of its TexText extension.
if [[ "${INKSCAPE}" == true ]]; then
  PKGS+=(inkscape gtksourceview3 jq python-tinycss2)
fi
sudo pacman -S --needed --noconfirm "${PKGS[@]}"
success "Successfully installed software!"

# -----------------------------------------------------------------------------
# Install "yay" - an Arch User Repository (AUR) helper
# -----------------------------------------------------------------------------

run_remote arch-linux/install-yay.sh

# -----------------------------------------------------------------------------
# Install AUR packages.
# -----------------------------------------------------------------------------

title "Installing software from AUR ..."
AUR=(vscodium-bin julia-bin openfortivpn-git ttf-ms-fonts)
# Icon theme for GNOME.
AUR+=(numix-icon-theme-git numix-square-icon-theme-git)
if [[ "${SEAFILE}" == true ]]; then
  AUR+=(seafile-client)
fi
yay -S --noconfirm --needed --answerclean All --answerdiff None \
  --removemake "${AUR[@]}"
success "Successfully installed software from AUR!"

# -----------------------------------------------------------------------------
# Apply system-wide settings.
# -----------------------------------------------------------------------------

title "Configuring system ..."

# Mask localsearch services, as they may take too much CPU resources.
sudo systemctl mask --global localsearch-3.service &>/dev/null
sudo systemctl mask --global localsearch-control-3.service &>/dev/null
sudo systemctl mask --global localsearch-writeback-3.service &>/dev/null
sudo systemctl mask --global tinysparql-xdg-portal-3.service &>/dev/null

# Create symbolic links for icons.
sudo ln -sfn \
  /usr/share/icons/Numix-Square/48/apps/transmission.svg \
  /usr/share/icons/Numix-Square/48/apps/com.transmissionbt.Transmission.svg

# Change lockout settings in PAM.
sudo sed -i \
  -e 's/^#\s*deny\s*=.*/deny = 5/' \
  -e 's/^#\s*fail_interval\s*=.*/fail_interval = 600/' \
  -e 's/^#\s*unlock_time\s*=.*/unlock_time = 300/' \
  /etc/security/faillock.conf
success "Successfully configured system!"

# -----------------------------------------------------------------------------
# Configure vim and nvim for the admin and root users.
# -----------------------------------------------------------------------------

run_remote linux/configure-nvim.sh
RUN_AS=sudo run_remote linux/configure-nvim.sh

# -----------------------------------------------------------------------------
# Install rootless Docker.
# -----------------------------------------------------------------------------

if [[ "${DOCKER}" == true ]]; then
  RUN_AS=sudo run_remote linux/install-docker.sh -n "${USERNAME}"
fi

# -----------------------------------------------------------------------------
# Install ClamAV.
# -----------------------------------------------------------------------------

if [[ "${CLAMAV}" == true ]]; then
  run_remote arch-linux/install-clamav.sh -n "${USERNAME}"
fi

# -----------------------------------------------------------------------------
# Install virtualization stack.
# -----------------------------------------------------------------------------

if [[ "${VIRTUALIZATION}" == true ]]; then
  run_remote arch-linux/install-virtualization.sh -n "${USERNAME}"
fi

success "Arch Linux system configuration finished!"

# -----------------------------------------------------------------------------
