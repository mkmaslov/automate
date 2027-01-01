#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates a Debian VM (UTM, Apple Silicon) for coding agents. The VM
# is installed unattended and contains rootless Docker, Codex and Claude Code.
# The host then connects to the VM using SSH.
# Run it as the user who will use the VM, in a desktop session (not over SSH).
# Required: UTM, and "brew install xorriso openssl"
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

# Display a status line without a newline
status() { cprint 1 "$WHITE" "$*"; }

# Display code or terminal commands
show_code() { cprint 1 "$WHITE" "->  $*\n"; }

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
CPUS=4
MEM_MB=8192
DISK_GB=40

USAGE='-n <vm-name> -u <username> -p <ssh-public-key-path>'
parse_args "n:VM_NAME u:VM_USER p:SSH_KEY_FILE" "$@"

# Homebrew may be missing from PATH of users who did not install it.
export PATH="$PATH:/opt/homebrew/bin"
# macOS ships LibreSSL, which cannot create SHA-512 password hashes.
OPENSSL="/opt/homebrew/opt/openssl/bin/openssl"
[[ -d /Applications/UTM.app ]] || terminate 'UTM is not installed'
command -v xorriso >/dev/null 2>&1 && [[ -x "$OPENSSL" ]] ||
  terminate 'Ask an admin to run: brew install xorriso openssl'

[[ "$VM_NAME" =~ ^[a-z][a-z0-9-]*$ ]] || terminate 'Invalid VM name'
[[ "$VM_USER" =~ ^[a-z_][a-z0-9_-]*$ && "$VM_USER" != root ]] ||
  terminate 'Invalid username'
require_user normal

# Run an AppleScript from stdin, its arguments are the VM name and "$@".
utm_script() { osascript - "$VM_NAME" "$@"; }

vm_exists() {
  utm_script <<'EOF'
on run argv
  tell application "UTM" to return exists virtual machine named (item 1 of argv)
end run
EOF
}

vm_is_stopped() {
  utm_script <<'EOF'
on run argv
  tell application "UTM"
    return status of virtual machine named (item 1 of argv) is stopped
  end tell
end run
EOF
}

vm_start() {
  utm_script >/dev/null <<'EOF'
on run argv
  tell application "UTM" to start virtual machine named (item 1 of argv)
end run
EOF
}

[[ "$(vm_exists)" == false ]] ||
  terminate "VM exists or UTM cannot be controlled: $VM_NAME"

SSH_PUBLIC_KEY="$(cat -- "$SSH_KEY_FILE")"
read -r KEY_TYPE KEY_DATA _ <<< "$SSH_PUBLIC_KEY"
[[ "$KEY_TYPE" == ssh-ed25519 && "$KEY_DATA" =~ ^[a-zA-Z0-9+/=]+$ ]] ||
  terminate 'Expected an ssh-ed25519 public key'
KEY_PRIVATE="$(realpath "${SSH_KEY_FILE%.pub}")"
[[ -r "$KEY_PRIVATE" ]] || terminate "Cannot read: $KEY_PRIVATE"

highlight 'Set password for user: root'
ROOT_HASH="$("$OPENSSL" passwd -6)"
highlight "Set password for user: $VM_USER"
USER_HASH="$("$OPENSSL" passwd -6)"

#------------------------------------------------------------------------------
# Build the installation ISO
#------------------------------------------------------------------------------

URL_ISO="https://cdimage.debian.org/debian-cd/current/arm64/iso-cd"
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
    awk '$2 ~ /^debian-[0-9.]+-arm64-netinst\.iso$/ { print $2 }')"
[[ -n "$ISO_NAME" ]] || terminate 'No arm64 netinst ISO found'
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

# Disk sizes are in MiB. The VM has no display, only a serial port, which UTM
# opens in a window on boot. A port with no interface given gets this
# built-in terminal, which cannot be requested directly. "SrPt" is the code
# of "serial ports": AppleScript reads these words as a class name instead.
utm_script "$PATH_TMP/debian-auto.iso" \
  "$CPUS" "$MEM_MB" "$((DISK_GB * 1024))" >/dev/null <<'EOF'
on run argv
  set {vmName, isoPath, cpus, memoryMb, diskMb} to argv
  set iso to POSIX file isoPath
  tell application "UTM"
    make new virtual machine with properties {backend:qemu, configuration:¬
      {name:vmName, architecture:"aarch64", hypervisor:true, uefi:true, ¬
      cpu cores:(cpus as integer), memory:(memoryMb as integer), ¬
      drives:{{removable:true, source:iso}, ¬
        {interface:VirtIO, guest size:(diskMb as integer)}}, ¬
      network interfaces:{{mode:shared}}, ¬
      «class SrPt»:{{port:0}}}}
  end tell
end run
EOF

# The installer powers the VM off when it is done.
highlight "Installing Debian, progress is visible in the UTM terminal ..."
vm_start
sleep 30
for _ in {1..360}; do
  [[ "$(vm_is_stopped)" == false ]] || break
  sleep 10
done
[[ "$(vm_is_stopped)" == true ]] ||
  terminate 'Installation did not finish in time'

# Remove the installation drive and boot from the disk.
utm_script >/dev/null <<'EOF'
on run argv
  tell application "UTM"
    set vm to virtual machine named (item 1 of argv)
    set config to configuration of vm
    set kept to {}
    repeat with disk in drives of config
      if removable of disk is false then set end of kept to contents of disk
    end repeat
    set drives of config to kept
    update configuration of vm with config
  end tell
end run
EOF
vm_start

# Find the VM's IP address in the DHCP leases of macOS: take the newest lease
# with the VM's name and check that SSH answers there.
IP=""
msg 'Waiting for the VM to get an IP address ...'
for _ in {1..90}; do
  IP="$(awk -F= -v name="$VM_NAME" '
    $1 ~ /name$/ { found = ($2 == name) }
    $1 ~ /ip_address$/ { ip = $2 }
    $1 ~ /lease$/ && found && $2 "" > best { best = $2 ""; newest = ip }
    END { print newest }
  ' /var/db/dhcpd_leases 2>/dev/null || true)"
  [[ -z "$IP" ]] || ! nc -z -G 2 "$IP" 3542 >/dev/null 2>&1 || break
  IP=""
  sleep 2
done
[[ -n "$IP" ]] || terminate 'The VM did not get an IP address'

#------------------------------------------------------------------------------
# Configure SSH and wait for the first boot setup
#------------------------------------------------------------------------------

install -d -m 0700 "$HOME/.ssh"
# A re-created VM has new host keys.
ssh-keygen -R "$VM_NAME" >/dev/null 2>&1 || true
append_block "# Agent VM: $VM_NAME" \
"Host $VM_NAME
  HostName $IP
  Port 3542
  User $VM_USER
  IdentityFile $KEY_PRIVATE
  HostKeyAlias $VM_NAME
  HostKeyAlgorithms ssh-ed25519" \
  "$HOME/.ssh/config"

# The script cannot answer prompts, so it accepts the new host key itself.
ssh_vm() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 -o IdentitiesOnly=yes \
    -o StrictHostKeyChecking=accept-new "$VM_NAME" "$@" 2>/dev/null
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
# Firewall instructions for the admin
#------------------------------------------------------------------------------

warning 'One-time firewall setup. Until it is done, the VM can reach this Mac.'
highlight 'Run "su - <admin-user>", then paste:'
cat <<'INSTRUCTIONS'

sudo tee /etc/pf.anchors/agent-vm >/dev/null <<'EOF'
pass in quick on bridge100 inet proto udp to any port 67
pass in quick on bridge100 proto { tcp, udp } to 192.168.64.1 port 53
block in quick on bridge100 to { self, 10/8, 172.16/12, 192.168/16, 169.254/16 }
block in quick on bridge100 inet6
pass in quick on bridge100 inet
pass out quick on bridge100 proto { tcp, udp } to any port { 68, 3542, 8000:8100 }
block out quick on bridge100
EOF

P=/Library/LaunchDaemons/agent-vm.pf.plist
sudo defaults write $P Label agent-vm.pf
sudo defaults write $P RunAtLoad -bool true
sudo defaults write $P ProgramArguments -array /sbin/pfctl -E \
  -a com.apple/000.agent-vm -f /etc/pf.anchors/agent-vm
sudo chmod 644 $P
sudo xattr -d com.apple.quarantine $P
sudo launchctl bootstrap system $P

INSTRUCTIONS
highlight 'Check: run "nc -l 9999" on the Mac and, in the VM:'
show_code "timeout 3 bash -c '</dev/tcp/192.168.64.1/9999' \\
    && echo REACHED || echo BLOCKED"
highlight 'It must print BLOCKED, without "Connection refused".'

#------------------------------------------------------------------------------
