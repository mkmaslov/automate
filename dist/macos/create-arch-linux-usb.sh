#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates a bootable Arch Linux USB drive on MacOS.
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

# Display a status line without a newline
status() { cprint 1 "$WHITE" "$*"; }

# Display a success message
success() { cprint 1 "$GREEN" "$*\n"; }

# Display a failure message
fail() { cprint 2 "$RED" "$*\n"; }

# Display an error message
error() { cprint 2 "$RED" "ERROR: $*\n"; }

# Display an error and terminate the script
terminate() { error "$@"; exit 1; }

# Prompt user for a text response
ask() {
  local OUTPUT_VAR="$1" INPUT
  cprint 1 "$BLUE" "${2:-} "
  IFS= read -r INPUT
  printf -v "$OUTPUT_VAR" '%s' "$INPUT"
}

# Ask a yes/no question, succeed if the answer is yes
# Arguments: QUESTION [DEFAULT], where DEFAULT is "y" (if omitted) or "n"
# DEFAULT is used for an empty or unrecognized answer
ask_yn() {
  local DEFAULT="${2:-y}" HINT="[Y/n]" RESPONSE
  [[ "$DEFAULT" == y ]] || HINT="[y/N]"
  ask RESPONSE "$1 $HINT?"
  case "$RESPONSE" in
    [yY]|[yY][eE][sS]) return 0 ;;
    [nN]|[nN][oO]) return 1 ;;
    *) [[ "$DEFAULT" == y ]] ;;
  esac
}

# Confirm further evaluation or exit
confirm_or_exit() {
  ask_yn "$1" n || terminate "Operation cancelled!"
}

# Prompt user to choose a single option out of a list
# Adapted from: https://unix.stackexchange.com/a/415155
single_choice() {
  # Validate that the terminal is interactive
  if ! [[ -t 0 && -t 1 ]]; then
    error "${FUNCNAME[0]} requires an interactive terminal"
    return 1
  fi

  # Parse arguments
  #local -n OUTPUT="$1"
  #local -n OPTIONS_LIST="$2"
  local OUTPUT_VAR="$1"
  local OPTIONS_VAR="$2"
  local -a OPTIONS_LIST
  eval "OPTIONS_LIST=(\"\${${OPTIONS_VAR}[@]}\")"
  local TITLE="${3:-}"
  local SUBTITLE="${4:-}"

  # Check if OPTIONS are empty
  if ! ((${#OPTIONS_LIST[@]} > 0)); then
    error "${FUNCNAME[0]} requires non-empty argument: OPTIONS"
    return 1
  fi

  # Print out title, subtitle and instructions
  [[ -n "${TITLE}" ]] && title "$TITLE\n"
  [[ -n "${SUBTITLE}" ]] && highlight "$SUBTITLE\n"
  printf '%s\n' "[ Navigate (Up/Down) | Confirm (Enter) ]"

  # Print the upper table border
  local MAX_LEN HR ESC OPTION
  #MAX_LEN=$(printf '%s\n' "${OPTIONS_LIST[@]}" | wc -L)
  MAX_LEN=$(printf '%s\n' "${OPTIONS_LIST[@]}" |
    awk '{ if (length > max) max = length } END { print max }')
  printf -v HR '%*s'  "$((MAX_LEN+7))" '' && HR=${HR// /—}
  printf '%s\n' "$HR"

  # Helper functions for terminal print control and key input
  ESC=$'\033'
  cursor_blink_on()  { printf "$ESC[?25h"; }
  cursor_blink_off() { printf "$ESC[?25l"; }
  cursor_to()        { printf "$ESC[$1;${2:-1}H"; }
  print_option()   { printf '[ ]   %s ' "$1"; }
  print_selected() { printf '[+]  %s[7m %s %s[27m' "$ESC" "$1" "$ESC"; }
  get_cursor_row()   { IFS=';' read -sdR -p $'\E[6n' ROW COL; echo ${ROW#*[}; }
  key_input()        { read -s -n3 KEY 2>/dev/null >&2
                        if [[ $KEY = $ESC[A ]]; then echo up;    fi
                        if [[ $KEY = $ESC[B ]]; then echo down;  fi
                        if [[ $KEY = ""     ]]; then echo enter; fi; }

  # Initially print empty new lines (scroll down if at bottom of screen)
  for OPTION in "${OPTIONS_LIST[@]}"; do printf "\n"; done
  # Print the lower table border
  printf '%s\n\n' "$HR"

  # Determine current screen position for overwriting the options
  local LAST_ROW=$(get_cursor_row)
  local START_ROW=$(($LAST_ROW - ${#OPTIONS_LIST[@]} - 2))

  # Ensure cursor and input echoing back on upon a ctrl+c during read -s
  single_choice_cleanup() {
    cursor_to $LAST_ROW
    cursor_blink_on
    trap - INT TERM
    return 130
  }
  trap single_choice_cleanup INT TERM
  cursor_blink_off

  # Main loop: wait for user response
  local SELECTED=0
  while true; do
    # Print options by overwriting lines
    local IDX=0
    for OPTION in "${OPTIONS_LIST[@]}"; do
      cursor_to "$((START_ROW + IDX))"
      if [[ $IDX -eq $SELECTED ]]; then
        print_selected "$OPTION"
      else
        print_option "$OPTION"
      fi
        ((IDX++)) || true
    done
    # User key control
    case "$(key_input)" in
      enter) break;;
      up)    ((SELECTED--)) || true;
              if [[ $SELECTED -lt 0 ]]; then SELECTED=$((${#OPTIONS_LIST[@]}-1)); fi;;
      down)  ((SELECTED++)) || true;
              if [[ $SELECTED -ge "${#OPTIONS_LIST[@]}" ]]; then SELECTED=0; fi;;
    esac
  done

  # Return cursor position back to normal
  cursor_to "$LAST_ROW"
  cursor_blink_on
  trap - INT TERM
  # Return user's choice
  #OUTPUT="$SELECTED"
  printf -v "$OUTPUT_VAR" '%s' "$SELECTED"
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

# Terminate the script unless certain CLI tools are installed
enforce_cmds() {
  local CMD
  for CMD in "$@"; do
    command -v "$CMD" >/dev/null 2>&1 ||
      terminate "Missing required command: $CMD"
  done
}

# Choose an external drive on MacOS
choose_disk_macos() {
  local OUTPUT_VAR="${1:-}"
  local TITLE="Choose an external drive:"
  # The loop variable must not be named like the caller's output variable
  local DEVICE INFO SIZE MODEL CHOICE
  local -a OPTIONS
  [ -n "$OUTPUT_VAR" ] || { error "Missing output variable name"; exit 1; }
  while IFS= read -r DEVICE; do
    INFO="$(diskutil info "$DEVICE")"
    SIZE="$(printf '%s\n' "$INFO" | awk -F: \
      '/Disk Size/ { sub(/^[ \t]+/, "", $2); sub(/ *\(.*/, "", $2); print $2; exit }')"
    MODEL="$(printf '%s\n' "$INFO" | awk -F: \
      '/Device \/ Media Name/ { sub(/^[ \t]+/, "", $2); print $2; exit }')"
    OPTIONS+=("$(printf '%s | %s | %s' "$DEVICE" "$SIZE" "$MODEL")")
  done < <(diskutil list external physical | awk '/^\/dev\/disk[0-9]+/ { print $1 }')
  [ "${#OPTIONS[@]}" -gt 0 ] || { error "No drives found."; exit 1; }
  single_choice CHOICE OPTIONS "$TITLE"
  printf -v "$OUTPUT_VAR" '%s' "${OPTIONS[$CHOICE]%% *}"
}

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
enforce_cmds gpg diskutil fdisk newfs_msdos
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
confirm_or_exit "Do you confirm that the GPG signature is correct"
success "Signature confirmed."

#------------------------------------------------------------------------------
# Write image to disk
#------------------------------------------------------------------------------

# Prompt for a target drive
choose_disk_macos DISK
confirm_or_exit \
  "Proceeding will erase all data on ${RED}${DISK}${BLUE}. Do you agree"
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
if ask_yn "Do you want to remove the cache directory"; then
  rm -rf "${PATH_CACHE}"
  success "Finished. ${PATH_CACHE} is removed."
else
  success "Finished. ${PATH_CACHE} is preserved."
fi

#------------------------------------------------------------------------------
