#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates a Debian VM (libvirt, visible in virt-manager) for
# coding agents. The VM is installed unattended and contains rootless Docker,
# Codex and Claude Code. The host then connects to the VM using SSH.
# Required packages: virt-install, libisoburn (xorriso), libvirt (running)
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
