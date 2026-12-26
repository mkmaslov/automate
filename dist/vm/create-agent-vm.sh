#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates a Debian VM (libvirt, visible in virt-manager) for
# coding agents. The VM is installed unattended and contains rootless Docker,
# Codex and Claude Code. The host then connects to the VM using SSH.
# Required packages: virt-install, libisoburn (xorriso), libvirt (running)
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

URL_REPO="https://raw.githubusercontent.com/mkmaslov/automate/main"

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
YELLOW=$'\033[1;33m'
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

# Display a warning message
warning() { cprint 2 "$YELLOW" "WARN: $*\n"; }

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

# Terminate the script unless it runs as root or as a normal user
# Argument: "root" or "normal"
require_user() {
  if [[ "$1" == root ]]; then
    [[ "$EUID" -eq 0 ]] || terminate "Run this script as root"
  else
    [[ "$EUID" -ne 0 ]] || terminate "Run this script as a normal user, not root"
  fi
}

# Check whether a file ends with a newline
file_ends_with_newline() {
  [[ ! -s "$1" ]] && return 0
  [[ "$(tail -c 1 "$1" | od -An -t x1 | tr -d ' ')" == "0a" ]]
}

# Append block of text to files, or replace the block if it is already there
# Block starts with a comment, ends with a horizontal line
# Arguments: COMMENT BLOCK FILE...
append_block() {
  local COMMENT="$1" BLOCK="$2" FILE
  local LINE FOOTER FULL_BLOCK TMP="" BLOCK_TMP
  shift 2
  printf -v LINE '%*s' 79 ''
  FOOTER="#${LINE// /-}"
  FULL_BLOCK="$(printf '%s\n%s\n%s\n' "$COMMENT" "$BLOCK" "$FOOTER")"
  BLOCK_TMP="$(mktemp "${TMPDIR:-/tmp}/block.XXXXXX")"
  trap 'rm -f "$TMP" "$BLOCK_TMP"' RETURN
  printf '%s' "$FULL_BLOCK" > "$BLOCK_TMP"
  for FILE in "$@"; do
    touch "$FILE"
    if grep -qxF "$COMMENT" "$FILE"; then
      TMP="$(mktemp "${FILE}.tmp.XXXXXX")"
      # To avoid awk failures, awk should read from a file
      awk -v start="$COMMENT" -v end="$FOOTER" -v block_file="$BLOCK_TMP" '
        $0 == start {
          while ((getline line < block_file) > 0) {
            print line
          }
          close(block_file)
          in_block = 1
          next
        }
        in_block && $0 == end {
          in_block = 0
          next
        }
        !in_block {
          print
        }
      ' "$FILE" > "$TMP" || return 1
      mv "$TMP" "$FILE"; TMP=""
      success "Updated block in $FILE: $COMMENT"
    else
      file_ends_with_newline "$FILE" || printf '\n' >> "$FILE"
      printf '%s\n' "$FULL_BLOCK" >> "$FILE"
      success "Added block to $FILE: $COMMENT"
    fi
  done
}

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

# VM resources, adjust if needed.
CPUS=8
MEM_MB=16384
DISK_GB=100

USAGE='-n <vm-name> -u <username> -p <ssh-public-key-path>'
USAGE+=' -o <host-user>'
parse_args "n:VM_NAME u:VM_USER p:SSH_KEY_FILE o:HOST_USER" "$@"
enforce_cmds xorriso virt-install virsh curl openssl sudo ssh

[[ "$VM_NAME" =~ ^[a-z][a-z0-9-]*$ ]] || terminate 'Invalid VM name'
[[ "$VM_USER" =~ ^[a-z_][a-z0-9_-]*$ && "$VM_USER" != root ]] ||
  terminate 'Invalid username'
require_user normal

# Manage VMs of the system instance (the one used by virt-manager) using sudo,
# the current user does not need to be in the "libvirt" group.
virsh() { sudo virsh -c qemu:///system "$@"; }
virt-install() { sudo virt-install --connect qemu:///system "$@"; }
highlight 'You may be prompted for a sudo password. (required for libvirt)'
virsh list >/dev/null || terminate 'No libvirt access: check libvirtd'
virsh dominfo "$VM_NAME" >/dev/null 2>&1 && terminate "VM exists: $VM_NAME"

# The host user (who will use the VM) owns the SSH key and its configuration.
as_host_user() { sudo -u "$HOST_USER" "$@"; }
HOST_HOME="$(get_home "$HOST_USER")"
SSH_PUBLIC_KEY="$(as_host_user cat -- "$SSH_KEY_FILE")"
read -r KEY_TYPE KEY_DATA _ <<< "$SSH_PUBLIC_KEY"
[[ "$KEY_TYPE" == ssh-ed25519 && "$KEY_DATA" =~ ^[a-zA-Z0-9+/=]+$ ]] ||
  terminate 'Expected an ssh-ed25519 public key'
KEY_PRIVATE="$(as_host_user realpath -- "${SSH_KEY_FILE%.pub}")"
as_host_user test -r "$KEY_PRIVATE" || terminate "Cannot read: $KEY_PRIVATE"

highlight 'Set password for user: root'
ROOT_HASH="$(openssl passwd -6)"
highlight "Set password for user: $VM_USER"
USER_HASH="$(openssl passwd -6)"

#------------------------------------------------------------------------------
# Build the installation ISO
#------------------------------------------------------------------------------

URL_ISO="https://cdimage.debian.org/debian-cd/current/amd64/iso-cd"
make_temp_dir PATH_TMP

# Download the preseed template and the provision script.
download "$URL_REPO/dist/vm/agent-vm.cfg" "$PATH_TMP/agent-vm.cfg"
download "$URL_REPO/dist/vm/provision-agent-vm.sh" "$PATH_TMP/provision.sh"

sed \
  -e "s|REPLACE_WITH_HOSTNAME|$VM_NAME|g" \
  -e "s|REPLACE_WITH_USERNAME|$VM_USER|g" \
  -e "s|REPLACE_WITH_ROOT_PASSWORD_HASH|$ROOT_HASH|g" \
  -e "s|REPLACE_WITH_USER_PASSWORD_HASH|$USER_HASH|g" \
  -e "s|REPLACE_WITH_PUBLIC_KEY_DATA|$KEY_DATA|g" \
  "$PATH_TMP/agent-vm.cfg" > "$PATH_TMP/preseed.cfg"

# Find and download the current netinst ISO.
ISO_NAME="$(curl -fsSL "$URL_ISO/SHA256SUMS" |
    awk '$2 ~ /^debian-[0-9.]+-amd64-netinst\.iso$/ { print $2 }')"
[[ -n "$ISO_NAME" ]] || terminate 'No amd64 netinst ISO found'
download "$URL_ISO/$ISO_NAME" "$PATH_TMP/$ISO_NAME"

# Make every GRUB entry load preseed.cfg, boot the first one automatically.
xorriso -osirrox on -indev "$PATH_TMP/$ISO_NAME" \
  -extract /boot/grub/grub.cfg "$PATH_TMP/grub.cfg"
awk '
  /^[[:space:]]*linux[[:space:]]/ && /---/ {
    sub(/---/, "auto=true priority=critical preseed/file=/cdrom/preseed.cfg ---")
    found = 1
  }
  { print }
  END {
    if (!found) exit 1
    print "set default=0"
    print "set timeout=3"
  }
' "$PATH_TMP/grub.cfg" > "$PATH_TMP/grub-auto.cfg"

# Inject the preseed, the provision script and the updated boot menu.
xorriso \
  -indev "$PATH_TMP/$ISO_NAME" \
  -outdev "$PATH_TMP/debian-auto.iso" \
  -map "$PATH_TMP/preseed.cfg" /preseed.cfg \
  -map "$PATH_TMP/provision.sh" /provision.sh \
  -map "$PATH_TMP/grub-auto.cfg" /boot/grub/grub.cfg \
  -boot_image any replay \
  -compliance no_emul_toc \
  -padding included

#------------------------------------------------------------------------------
# Create the VM
#------------------------------------------------------------------------------

# The ISO must be readable by the QEMU user, which cannot enter $HOME.
PATH_ISO="/var/lib/libvirt/images/$VM_NAME-install.iso"
highlight 'You may be prompted for a sudo password. (required to copy the ISO)'
sudo install -D -m 0644 "$PATH_TMP/debian-auto.iso" "$PATH_ISO"

# The installer powers the VM off when it is done.
highlight "Installing Debian, progress is visible in virt-manager ..."
virt-install \
  --name "$VM_NAME" \
  --memory "$MEM_MB" \
  --vcpus "$CPUS" \
  --cpu host-passthrough \
  --os-variant debian13 \
  --boot uefi \
  --disk "size=$DISK_GB,bus=virtio" \
  --network network=default,model=virtio \
  --cdrom "$PATH_ISO" \
  --noautoconsole --noreboot --wait 60
# virt-install exits successfully on timeout, leaving the VM running.
# Refresh sudo credentials, which may have expired during the installation.
sudo -v
[[ "$(virsh domstate "$VM_NAME")" == 'shut off' ]] ||
  terminate 'Installation did not finish in time'

# Eject the ISO (unless virt-install already did) and boot from the disk.
CDROM="$(virsh domblklist "$VM_NAME" --details |
  awk '$2 == "cdrom" && $4 != "-" { print $3 }')"
[[ -z "$CDROM" ]] || virsh change-media "$VM_NAME" "$CDROM" --eject --config
sudo rm -f "$PATH_ISO"
virsh start "$VM_NAME"

# Find the VM's IP address and keep it using a DHCP reservation.
MAC="$(virsh domiflist "$VM_NAME" | awk '$2 == "network" { print $5 }')"
IP=""
for _ in {1..60}; do
  IP="$(virsh domifaddr "$VM_NAME" --source lease |
    awk '/ipv4/ { sub(/\/.*/, "", $4); print $4 }' || true)"
  [[ -z "$IP" ]] || break
  sleep 2
done
[[ -n "$IP" ]] || terminate 'The VM did not get an IP address'
virsh net-update default add ip-dhcp-host \
  "<host mac='$MAC' name='$VM_NAME' ip='$IP'/>" --live --config ||
  warning "Could not reserve $IP, the VM's address may change"

#------------------------------------------------------------------------------
# Configure SSH and wait for the first boot setup
#------------------------------------------------------------------------------

as_host_user install -d -m 0700 "$HOST_HOME/.ssh"
# A re-created VM has new host keys.
as_host_user ssh-keygen -R "$IP" >/dev/null 2>&1 || true
# Edit a copy of the host user's SSH config, then write it back.
PATH_CONFIG="$PATH_TMP/ssh-config"
as_host_user cat "$HOST_HOME/.ssh/config" > "$PATH_CONFIG" 2>/dev/null || true
append_block "# Agent VM: $VM_NAME" \
"Host $VM_NAME
  HostName $IP
  Port 3542
  User $VM_USER
  IdentityFile $KEY_PRIVATE
  IdentitiesOnly yes
  StrictHostKeyChecking accept-new" \
  "$PATH_CONFIG"
as_host_user tee "$HOST_HOME/.ssh/config" < "$PATH_CONFIG" >/dev/null

ssh_vm() {
  as_host_user ssh -o BatchMode=yes -o ConnectTimeout=5 "$VM_NAME" "$@" 2>/dev/null
}

# Rootless Docker and the agents are installed at the first boot (~10 min).
msg 'Waiting for Docker and agents to be installed ...'
READY=false
for _ in {1..180}; do
  if ssh_vm test -e /var/lib/agent-vm-ready; then READY=true; break; fi
  if ssh_vm systemctl is-failed --quiet agent-vm-setup.service; then
    ssh_vm tail -n 30 /var/log/agent-vm-setup.log || true
    terminate 'Setup failed, log: /var/log/agent-vm-setup.log in the VM'
  fi
  sleep 10
done
[[ "$READY" == true ]] || terminate 'Timed out waiting for the VM setup'

success "VM is ready: ssh $VM_NAME"
highlight 'Log in to the agents inside the VM: codex, claude.'

#------------------------------------------------------------------------------
