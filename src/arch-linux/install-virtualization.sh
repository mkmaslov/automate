#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install the virtualization stack (QEMU/KVM, libvirt, virt-manager).
# It supports:
# - CLI Linux guests
# - Windows GUI guests (UEFI, TPM 2.0, SPICE, VirtIO drivers)
# - shared folders using virtiofs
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

title "Installing virtualization stack ..."

# Verify that the AUR helper is available
enforce_cmds yay

highlight "You may be prompted for a sudo password. (required to use pacman)"
PKGS=()
# QEMU/KVM, libvirt and GUI. qemu-base includes virtiofsd (shared folders).
PKGS+=(qemu-base libvirt virt-manager dmidecode)
# Default NAT network. "iptables" provides "iptables-nft" required by libvirt.
PKGS+=(dnsmasq iptables)
# Display, clipboard and audio of graphical guests.
PKGS+=(qemu-hw-display-qxl qemu-hw-display-virtio-vga)
PKGS+=(qemu-ui-spice-core qemu-chardev-spice qemu-audio-spice)
# UEFI firmware and TPM emulator, required by Windows 11.
PKGS+=(edk2-ovmf swtpm)
sudo pacman -S --needed --noconfirm "${PKGS[@]}"

# VirtIO drivers ISO for Windows guests (disk, network, virtiofs).
yay -S --answerclean All --answerdiff None --removemake virtio-win

# Allow the user to manage VMs without a password, requires a re-login.
sudo usermod -aG libvirt "$(id -un)"
sudo systemctl enable --now libvirtd.service

# Start the default NAT network now and after every boot.
sudo virsh net-autostart default
# Ignore the error if the network is already active.
sudo virsh net-start default || true

success "Successfully installed virtualization stack!"
highlight "Log out and back in to apply the \"libvirt\" group membership."

#------------------------------------------------------------------------------
