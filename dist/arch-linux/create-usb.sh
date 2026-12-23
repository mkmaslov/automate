#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script creates a bootable USB drive using the latest Arch Linux image.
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

# Choose a disk drive on Linux
choose_disk_linux() {
  local OUTPUT_VAR="${1:-}" TITLE="${2:-}" SUBTITLE="${3:-}"
  local RAW CHOICE
  local -a OPTIONS
  # Raw output escapes spaces inside values as "\x20" and keeps empty
  # columns, so fields can be split on single spaces. Empty transport -> "-".
  RAW=$(lsblk -dnro NAME,SIZE,TRAN,MODEL | awk -F'[ ]' -v OFS='|' '{
    gsub(/\\x20/, " ", $4); if ($3 == "") $3 = "-"
    print "/dev/" $1, $3, $2, substr($4, 1, 20)}')
  mapfile -t OPTIONS < <(printf '%s\n' "$RAW" | column -t -s "|" -o " | ")
  single_choice CHOICE OPTIONS "$TITLE" "$SUBTITLE"
  printf -v "$OUTPUT_VAR" '%s' "${OPTIONS[$CHOICE]%% *}"
}

# Unmount all partitions of a chosen disk drive
unmount_disk_partitions() {
  local DISK=$1
  local PARTITION
  while read -r PARTITION; do
    [[ -n $PARTITION ]] || continue
    sudo umount -q -- "$PARTITION" || true
  done < <(lsblk -ln -o PATH "$DISK" | tail -n +2)
}

# Return partition NUM on device DISK
get_path_partition() {
  local DISK=$1
  local NUM=$2
  case "$DISK" in
    *[0-9]) printf '%sp%s\n' "$DISK" "$NUM" ;;
    *)      printf '%s%s\n' "$DISK" "$NUM" ;;
  esac
}

# Return number of the next free partition on DISK
get_next_free_partition_number() {
  local DISK=$1
  lsblk -nr -o PARTN "$DISK" | awk '
    BEGIN { max = 0 }
    $1 > max { max = $1 }
    END { print max + 1 }
  '
}

# Clean up on exit: unmount drives, if mounted
PATH_MOUNT="/mnt/arch-create-usb-cache"
cleanup() {
  local RC=$?
  if [[ -n ${PATH_MOUNT:-} ]]; then
    if mountpoint -q "$PATH_MOUNT"; then
      sudo umount "$PATH_MOUNT" || true
    fi
    [[ -d "$PATH_MOUNT" ]] && sudo rmdir "$PATH_MOUNT" 2>/dev/null || true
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
msg "archlinux.org: ${PGP_KEY::-1}"
confirm_or_exit "Do you confirm that the GPG signature is correct"
success "Signature confirmed."

#------------------------------------------------------------------------------
# Write image to disk
#------------------------------------------------------------------------------

# Prompt for a target drive
TITLE="Select a USB drive (entire block device, not a partition):"
choose_disk_linux DISK "$TITLE"
confirm_or_exit \
  "Proceeding will erase all data on ${RED}${DISK}${BLUE}. Do you agree"
success "Proceeding with ${DISK}."

title "Writing data to USB drives requires superuser privileges:"
# Unmount disk partitions and clean up the filesystem
unmount_disk_partitions "$DISK"
sudo wipefs --all -- "$DISK" >/dev/null
# Write image into the selected USB disk
status "Writing Arch Linux image to the USB drive: "
fail "DO NOT REMOVE THE DRIVE!"
sudo dd bs=4M if="${PATH_IMAGE}" \
  of="${DISK}" conv=fsync oflag=direct status=progress
# Update partition table
msg "Updating information about disk partitions, please wait."
sudo sync ; sudo partprobe "$DISK" ; sudo udevadm settle
success "Image written to ${DISK}."

# Create a FAT32 partition that spans the entire free space on the drive
msg "Creating data partition:"
PART_NUM="$(get_next_free_partition_number "$DISK")"
printf 'n\np\n%s\n\n\nw\n' "$PART_NUM" | sudo fdisk "$DISK" >/dev/null 2>&1
msg "Updating information about disk partitions, please wait."
sudo sync ; sudo partprobe "$DISK" ; sudo udevadm settle
PATH_PART="$(get_path_partition "$DISK" "$PART_NUM")"
sudo mkfs.vfat -F32 "${PATH_PART}" >/dev/null 2>&1
success "Data partition ${PATH_PART} created."

# Mount the partition and download Arch Linux installation script
title "Downloading Arch Linux installation script:"
sudo mkdir -p "${PATH_MOUNT}"
sudo mount "${PATH_PART}" "${PATH_MOUNT}"
URL_SCRIPT="${URL_REPO}/dist/arch-linux/install.sh"
download "${URL_SCRIPT}" "${PATH_CACHE}/install.sh"
sudo mv "${PATH_CACHE}/install.sh" "${PATH_MOUNT}/install.sh" >/dev/null 2>&1
sudo umount "${PATH_MOUNT}"
sudo rmdir "${PATH_MOUNT}"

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
