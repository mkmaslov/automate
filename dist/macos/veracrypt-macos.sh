#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script mounts/unmounts Veracrypt containers on MacOS.
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
YELLOW=$'\033[1;33m'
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

# Show script-specific usage and exit
usage() {
  [[ -n "${USAGE:-}" ]] || terminate "USAGE is not defined"
  fail "Usage: ${0##*/} $USAGE"
  exit 1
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

#------------------------------------------------------------------------------
# Script-specific functions
#------------------------------------------------------------------------------

# Show usage instructions and exit
usage() { msg "Usage: ${0##*/} [--mount | --unmount | --create-drive]" ; exit 1 ; }

# Get Veracrypt disk label: source or mapped
get_vc_disk() {
  local mode="$1" source_disk="${2:-}"
  sudo veracrypt --text --list |
    awk -v mode="$mode" -v src="$source_disk" '
      /^/ {
        for (i = 1; i <= NF; i++)
          if ($i ~ /^\/dev\/disk[0-9]+$/ &&
            (mode == "source" || (mode == "mapped" && $i != src))) {
            print $i
            exit
          }
      }
    '
}

# Rename Veracrypt volume if assigned /Volume/Untitled by default
rename_vc_volume() {
  if [ -d "$PATH_VOLUME_DEFAULT" ] && [ ! -e "$PATH_VOLUME_TARGET" ]; then
    sudo diskutil rename "$PATH_VOLUME_DEFAULT" "$NAME_VOLUME" >/dev/null
  fi
}

# Mount a drive: in Veracrypt, then in diskutil
vc_mount() {
  title "Mounting Veracrypt drive..."
  enforce_cmds sudo diskutil veracrypt awk
  local source_disk
  choose_disk_macos source_disk
  mkdir -p "${PATH_VC_MOUNT}"
  sudo veracrypt --text --mount "${source_disk}" "${PATH_VC_MOUNT}" \
    --filesystem=none --pim=0 --keyfiles="" --protect-hidden=no
  local mapped_disk
  mapped_disk="$(get_vc_disk mapped "$source_disk")"
  [ -n "$mapped_disk" ] || { error "Could not detect VeraCrypt mapped disk"; exit 1; }
  msg "VeraCrypt source disk: $source_disk"
  msg "VeraCrypt mapped disk: $mapped_disk"
  sudo diskutil mount "$mapped_disk"
  rename_vc_volume
  success "Veracrypt volume mounted successfully at: ${PATH_VOLUME_TARGET}"
}

# Unmount the drive
vc_unmount() {
  title "Unmounting Veracrypt drive..."
  enforce_cmds sudo diskutil veracrypt awk
  local source_disk
  source_disk="$(get_vc_disk source)"
  [ -n "$source_disk" ] || { error "Could not detect VeraCrypt source disk"; exit 1; }
  local mapped_disk
  mapped_disk="$(get_vc_disk mapped "$source_disk")"
  [ -n "$mapped_disk" ] || { error "Could not detect VeraCrypt mapped disk"; exit 1; }
  msg "Unmounting mapped disk: $mapped_disk"
  sudo diskutil unmount "$mapped_disk" || true
  msg "Dismounting VeraCrypt source disk: $source_disk"
  sudo veracrypt --text --dismount "$source_disk"
  success 'Unmounted successfully.'
}

# Create a full-disk Veracrypt container with exFAT on selected drive
vc_create_drive() {
  title "Creating full-disk Veracrypt container..."
  enforce_cmds sudo diskutil veracrypt
  local source_disk confirm
  choose_disk_macos source_disk
  MSG_STR="Proceeding will erase all data on"
  MSG_STR+="${RED} ${source_disk}${YELLOW}. Do you agree"
  if ask_yn "${MSG_STR}" n; then
    success "Proceeding with ${source_disk}."
    local raw_disk="${source_disk/disk/rdisk}"
    sudo diskutil unmountDisk force "$source_disk" || true
    sudo veracrypt --text --create "$raw_disk" --quick \
      --volume-type=normal --encryption=AES --hash=SHA-512 \
      --filesystem=exFAT --pim=0 --keyfiles="" --random-source=/dev/urandom
    success "Created full-disk Veracrypt container on: $source_disk."
  else
    error "canceling operation."
  fi
}


#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

# Since Veracrypt is used with '--filesystem=none',
# PATH_VC_MOUNT is only required for bookkeeping
PATH_VC_MOUNT="${HOME}/Documents/Veracrypt"
NAME_VOLUME="Veracrypt"
PATH_VOLUME_DEFAULT="/Volumes/Untitled"
PATH_VOLUME_TARGET="/Volumes/${NAME_VOLUME}"

case "${1:-}" in
    --mount) vc_mount ;;
    --unmount) vc_unmount ;;
    --create-drive) vc_create_drive ;;
    -h|--help|"") usage ;;
    *) error "Unknown argument: $1"; usage ;;
esac

#------------------------------------------------------------------------------
