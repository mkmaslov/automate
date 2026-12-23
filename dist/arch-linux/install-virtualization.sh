#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install the virtualization stack (QEMU/KVM, libvirt).
# Usage: -n USERNAME (the user who will manage virtual machines)
# It supports:
# - CLI Linux guests
# - Windows GUI guests (UEFI, TPM 2.0, SPICE)
# - shared folders using virtiofs
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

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

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

# Parse CLI arguments.
USAGE="-n USERNAME"
parse_args "n:USERNAME" "$@"

title "Installing virtualization stack ..."

highlight "You may be prompted for a sudo password. (required to use pacman)"
PKGS=()
# QEMU/KVM, libvirt and GUI. qemu-base includes virtiofsd (shared folders).
PKGS+=(qemu-base libvirt dmidecode)
# Default NAT network. "iptables" provides "iptables-nft" required by libvirt.
PKGS+=(dnsmasq iptables)
# Display, clipboard and audio of graphical guests.
PKGS+=(qemu-hw-display-qxl qemu-hw-display-virtio-vga)
PKGS+=(qemu-ui-spice-core qemu-chardev-spice qemu-audio-spice)
# UEFI firmware and TPM emulator, required by Windows 11.
PKGS+=(edk2-ovmf swtpm)
sudo pacman -S --needed --noconfirm "${PKGS[@]}"

# Allow the user to manage VMs without a password, requires a re-login.
sudo usermod -aG libvirt "${USERNAME}"
sudo systemctl enable --now libvirtd.service

# Start the default NAT network now and after every boot.
sudo virsh net-autostart default
# Ignore the error if the network is already active.
sudo virsh net-start default || true

success "Successfully installed virtualization stack!"
highlight "Log out and back in to apply the \"libvirt\" group membership."

#------------------------------------------------------------------------------
