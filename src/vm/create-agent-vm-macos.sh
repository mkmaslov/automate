#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates a Debian VM (UTM, Apple Silicon) for coding agents. The VM
# is installed unattended and contains rootless Docker, Codex and Claude Code.
# The host then connects to the VM using SSH.
# Run it as the user who will use the VM, in a desktop session (not over SSH).
# Required: UTM, and "brew install xorriso openssl"
#------------------------------------------------------------------------------

# BEGIN_SHARED
#------------------------------------------------------------------------------
# This is a placeholder replaced with "shared.sh" when bundling.
# The script fails if the template is run directly.
printf '\e[1;31mERROR: this is a template script, do NOT run this\e[0m\n' >&2
return 1 2>/dev/null || exit 1
#------------------------------------------------------------------------------
# END_SHARED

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
