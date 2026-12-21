#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates a bootable Arch Linux USB drive on MacOS.
#------------------------------------------------------------------------------

# BEGIN_SHARED
#------------------------------------------------------------------------------
# This is a placeholder replaced with "shared.sh" when bundling.
# The script fails if the template is run directly.
printf '\e[1;31mERROR: this is a template script, do NOT run this\e[0m\n' >&2
return 1 2>/dev/null || exit 1
#------------------------------------------------------------------------------
# END_SHARED

# Clean up on exit: unmount the data partition, if mounted
cleanup() {
  local RC=$?
  if [[ -n ${PATH_PART:-} ]]; then
    sudo diskutil unmount "$PATH_PART" >/dev/null 2>&1 || true
  fi
  exit "$RC"
}
trap cleanup EXIT INT TERM

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

#------------------------------------------------------------------------------
# Download and verify disk image
#------------------------------------------------------------------------------

title "Welcome to Arch Linux USB medium creation tool!"
enforce_cmds gpg diskutil fdisk newfs_msdos || \
  terminate "Install the missing tools (GnuPG: brew install gnupg)."
title "Downloading the latest Arch Linux image and its GPG signature:"

# Download Arch Linux image and its GPG signature
PATH_CACHE="/tmp/arch-create-usb-cache"
PATH_IMAGE="${PATH_CACHE}/arch.iso"
PATH_SIG="${PATH_CACHE}/arch.sig"
# Use download mirror for Austria
# Mirrors for other countries: https://archlinux.org/download/
URL_ISO="https://mirror.easyname.at/archlinux/iso/latest/archlinux-x86_64.iso"
if [[ -f "${PATH_IMAGE}" && -f "${PATH_SIG}" ]]; then
  success "Cached image and signature found. Skipping download."
else
  # Create cache directory, if missing
  mkdir -p -- "${PATH_CACHE}"
  download "${URL_ISO}.sig" "${PATH_SIG}"
  download "${URL_ISO}" "${PATH_IMAGE}"
  success "Downloaded image and its GPG signature."
fi

# Verify image signature
title "Verifying image signature:"
msg "Output below should contain \"Good signature from ...\" line:"
# Status fd 3 passes the signing key fingerprint in a parsable form
FPR_GPG=$(gpg --keyserver-options auto-key-retrieve --status-fd 3 \
  --verify "${PATH_SIG}" "${PATH_IMAGE}" 3>&1 >&2 | \
  awk '/VALIDSIG/ { print $NF }')
# Format as on the website: groups of four, double space in the middle
FPR_GPG=$(printf '%s' "$FPR_GPG" | \
  sed -E 's/.{4}/& /g; s/(([0-9A-F]{4} ){5})/\1 /; s/ +$//')
PGP_KEY=$(curl --silent https://archlinux.org/download/ | \
  grep -o "title=\"PGP key search.*\"" | cut -d " " -f 5-14)
msg "Fingerprints should match (the second one is from the website):"
msg "gpg:           ${FPR_GPG}"
msg "archlinux.org: ${PGP_KEY%?}"
confirm_or_exit "Do you confirm that the GPG signature is correct [y/N]?"
success "Signature confirmed."

#------------------------------------------------------------------------------
# Write image to disk
#------------------------------------------------------------------------------

# Prompt for a target drive
choose_disk_macos DISK
confirm_or_exit \
  "Proceeding will erase all data on ${RED}${DISK}${BLUE}. Do you agree [y/N]?"
success "Proceeding with ${DISK}."

title "Writing data to USB drives requires superuser privileges:"
# Unmount disk partitions and clear the partition map
sudo diskutil unmountDisk "$DISK" >/dev/null
sudo diskutil eraseDisk FREE EMPTY "$DISK" >/dev/null
# Write image into the selected USB disk (raw device is much faster)
status "Writing Arch Linux image to the USB drive: "
fail "DO NOT REMOVE THE DRIVE!"
msg "BSD dd shows no progress, press Ctrl+T to display it."
sudo dd bs=4m if="${PATH_IMAGE}" of="${DISK/disk/rdisk}"
sudo sync
# MacOS may auto-mount the written image
sudo diskutil unmountDisk "$DISK" >/dev/null 2>&1 || true
success "Image written to ${DISK}."

# Create a FAT32 partition that spans the entire free space on the drive
msg "Creating data partition:"
# Find the first unused MBR slot and the first free sector (1 MiB aligned)
read -r PART_NUM START SIZE < <(sudo fdisk "$DISK" | awk '
  /sectors\]/ { s = $0; sub(/.*\[ */, "", s); total = s + 0 }
  /^ *[1-4]:/ {
    s = $0; sub(/.*\[ */, "", s); sub(/\].*/, "", s)
    split(s, a, / +- +/)
    if ($2 == "00") { if (!slot) slot = $1 + 0 }
    else if (a[1] + a[2] > end) end = a[1] + a[2]
  }
  END {
    start = int((end + 2047) / 2048) * 2048
    printf "%d %d %d\n", slot, start, total - start
  }')
# Fields: partition id (FAT32 LBA), CHS mode, first sector, size in sectors
printf 'edit %s\n0B\nn\n%s\n%s\nwrite\nquit\n' "$PART_NUM" "$START" "$SIZE" | \
  sudo fdisk -e "$DISK" >/dev/null 2>&1
sudo diskutil unmountDisk "$DISK" >/dev/null 2>&1 || true
# Wait for the new partition to appear
PATH_PART="${DISK}s${PART_NUM}"
for _ in 1 2 3 4 5; do
  [[ -b "$PATH_PART" ]] && break
  sleep 1
done
# MacOS may ignore MBR partitions added next to the hybrid ISO image
[[ -b "$PATH_PART" ]] || \
  terminate "MacOS did not recognize the new partition ${PATH_PART}!"
sudo newfs_msdos -F 32 -v ARCHDATA "${PATH_PART/disk/rdisk}" >/dev/null 2>&1
success "Data partition ${PATH_PART} created."

# Mount the partition and download Arch Linux installation script
title "Downloading Arch Linux installation script:"
sudo diskutil mount "${PATH_PART}" >/dev/null
PATH_MOUNT="$(diskutil info "${PATH_PART}" | \
  awk -F': *' '/Mount Point/ { print $2 }')"
URL_SCRIPT="${URL_REPO}/dist/arch-linux/install.sh"
download "${URL_SCRIPT}" "${PATH_CACHE}/install.sh"
sudo cp "${PATH_CACHE}/install.sh" "${PATH_MOUNT}/install.sh"
sudo diskutil unmount "${PATH_PART}" >/dev/null

# Print out further instructions
success "USB installation medium created."
msg "Arch Linux installation script (install.sh) is placed into the root" \
  "folder of the ${PATH_PART} partition."
msg "You could use the same partition to store \"authorized_keys\" file" \
  "for an SSH server."

# Prompt whether to remove the cache directory (yes, by default)
ask RESPONSE "Do you want to remove the cache directory [Y/n]?"
case "$RESPONSE" in
  [nN]|[nN][oO]) success "Finished. ${PATH_CACHE} is preserved." ;;
  *) rm -rf "${PATH_CACHE}"
     success "Finished. ${PATH_CACHE} is removed." ;;
esac

#------------------------------------------------------------------------------
