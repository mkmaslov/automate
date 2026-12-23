#!/usr/bin/env bash
set -Eeuo pipefail

#------------------------------------------------------------------------------
# This script performs basic Arch Linux installation
#
# The installation includes:
# - (optional) secure boot chain
#   (UEFI Secure Boot -> Unified Kernel Image -> LUKS-encrypted root partition)
# - robust desktop environment
#   (Wayland compositor + GNOME with minimum packages)
# - sandboxing and access control (Flatpak and AppArmor)
# - network protection (UFW firewall)
#
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

URL_REPO="https://raw.githubusercontent.com/mkmaslov/automate/main"

#══════════════════════════════════════════════════════════════════════════════
# FUNCTIONS
#══════════════════════════════════════════════════════════════════════════════

#------------------------------------------------------------------------------
# Colored output
#------------------------------------------------------------------------------

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
YELLOW=$'\033[1;33m'
BLUE=$'\033[1;34m'
WHITE=$'\033[1;37m'
COLOR_OFF=$'\033[0m'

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
# Report a missing argument without terminating the script
bad_arg() { error "$1 called without argument: $2"; return 1; }

#------------------------------------------------------------------------------
# User interaction prompts
#------------------------------------------------------------------------------

# Prompt user for a text response
#ask() {
#  local -n OUTPUT="${1:-}"
#  local PROMPT="${2:-}"
#  cprint 1 "$YELLOW" "$PROMPT "
#  read -r OUTPUT
#}
ask() {
  local output_var="$1" input
  cprint 1 "$BLUE" "${2:-} "
  IFS= read -r input
  printf -v "$output_var" '%s' "$input"
}

# Prompt user for a hidden text response
ask_secret() {
  local output_var="$1" input
  cprint 1 "$BLUE" "${2:-} "
  IFS= read -rs input
  printf '\n'
  printf -v "$output_var" '%s' "$input"
}

# Confirm further evaluation or exit
confirm_or_exit() {
  local response
  ask response "$1"
  if [[ ! $response =~ ^([yY]|[yY][eE][sS])$ ]]; then
    error "Operation cancelled!"
    exit 1
  fi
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

# Prompt user to check any number of options in a list
# Arguments: OUTPUT_VAR OPTIONS_VAR [DEFAULTS_VAR] [TITLE] [SUBTITLE]
# DEFAULTS_VAR is an optional array of "true"/"false" initial states
# OUTPUT_VAR receives an array of "true"/"false", one per option
# Adapted from: https://unix.stackexchange.com/a/673436
multi_choice() {
  # Validate that the terminal is interactive
  if ! [[ -t 0 && -t 1 ]]; then
    error "${FUNCNAME[0]} requires an interactive terminal"
    return 1
  fi

  # Parse arguments
  local OUTPUT_VAR="$1"
  local OPTIONS_VAR="$2"
  local DEFAULTS_VAR="${3:-}"
  local TITLE="${4:-}"
  local SUBTITLE="${5:-}"
  local -a OPTIONS_LIST DEFAULTS_LIST CHECKED=()
  eval "OPTIONS_LIST=(\"\${${OPTIONS_VAR}[@]}\")"
  [[ -z "${DEFAULTS_VAR}" ]] ||
    eval "DEFAULTS_LIST=(\"\${${DEFAULTS_VAR}[@]}\")"
  local COUNT="${#OPTIONS_LIST[@]}"
  if ((COUNT == 0)); then
    error "${FUNCNAME[0]} requires non-empty argument: OPTIONS"
    return 1
  fi

  # Print out title, subtitle and instructions
  [[ -n "${TITLE}" ]] && title "$TITLE\n"
  [[ -n "${SUBTITLE}" ]] && highlight "$SUBTITLE\n"
  printf '%s\n' "[ Navigate (Up/Down) | Toggle (Space) | Confirm (Enter) ]"

  # Print the upper table border
  local MAX_LEN HR IDX
  MAX_LEN=$(printf '%s\n' "${OPTIONS_LIST[@]}" |
    awk '{ if (length > max) max = length } END { print max }')
  printf -v HR '%*s'  "$((MAX_LEN+7))" '' && HR=${HR// /—}
  printf '%s\n' "$HR"

  # Helper functions for terminal print control
  local ESC=$'\033'
  cursor_blink_on()  { printf "$ESC[?25h"; }
  cursor_blink_off() { printf "$ESC[?25l"; }
  cursor_to()        { printf "$ESC[$1;${2:-1}H"; }
  get_cursor_row()   { IFS=';' read -sdR -p $'\E[6n' ROW COL; echo ${ROW#*[}; }

  # Populate the selection from defaults, print empty lines for the options
  for ((IDX=0; IDX<COUNT; IDX++)); do
    [[ "${DEFAULTS_LIST[IDX]:-}" == true ]] &&
      CHECKED+=(true) || CHECKED+=(false)
    printf '\n'
  done
  # Print the lower table border
  printf '%s\n' "$HR"

  # Determine current screen position for overwriting the options
  local LAST_ROW=$(get_cursor_row)
  local START_ROW=$((LAST_ROW - 1 - COUNT))

  # Print options by overwriting lines, highlight the option number $1
  print_checklist() {
    local IDX MARK
    for ((IDX=0; IDX<COUNT; IDX++)); do
      MARK="[ ]"
      [[ "${CHECKED[IDX]}" == true ]] && MARK="[+]"
      cursor_to "$((START_ROW + IDX))"
      if ((IDX == $1)); then
        printf '%s  %s[7m %s %s[27m' "$MARK" "$ESC" "${OPTIONS_LIST[IDX]}" "$ESC"
      else
        printf '%s   %s ' "$MARK" "${OPTIONS_LIST[IDX]}"
      fi
    done
  }

  # Restore the cursor upon interruption, restore previous traps afterwards
  local OLD_TRAPS
  OLD_TRAPS="$(trap -p INT TERM)"
  trap 'cursor_blink_on; printf "\n"; exit 130' INT TERM
  cursor_blink_off

  # Main loop: wait for user response
  local ACTIVE=0 KEY REST
  while true; do
    print_checklist "$ACTIVE"
    # User key control (arrow keys are escape sequences of three characters)
    KEY="" REST=""
    IFS= read -rsn1 KEY
    if [[ "$KEY" == "$ESC" ]]; then
      IFS= read -rsn2 -t 1 REST || true
      KEY+="$REST"
    fi
    case "$KEY" in
      "")           print_checklist -1; break ;;
      " ")          if [[ "${CHECKED[ACTIVE]}" == true ]]; then
                      CHECKED[ACTIVE]=false
                    else
                      CHECKED[ACTIVE]=true
                    fi ;;
      k|"$ESC[A")   ACTIVE=$(((ACTIVE + COUNT - 1) % COUNT)) ;;
      j|"$ESC[B")   ACTIVE=$(((ACTIVE + 1) % COUNT)) ;;
    esac
  done

  # Return cursor position back to normal
  cursor_to "$LAST_ROW"
  cursor_blink_on
  trap - INT TERM
  eval "${OLD_TRAPS}"
  # Return the selection
  eval "${OUTPUT_VAR}=(\"\${CHECKED[@]}\")"
}

#------------------------------------------------------------------------------
# Data loaders
#------------------------------------------------------------------------------

# Download a file using curl or wget
# The file is fetched into a temporary one first: AppArmor profiles may confine
# curl to /tmp and parts of $HOME (i.e. no shell rc files, no system paths).
# This also keeps an existing file intact if the download fails.
download() {
  local URL="${1:-}"
  [[ -n "$URL" ]] || bad_arg "${FUNCNAME[0]}" "URL"
  local PATH_OUT="${2:-}"
  [[ -n "$PATH_OUT" ]] || bad_arg "${FUNCNAME[0]}" "PATH_OUT"
  local TMP_OUT
  TMP_OUT="$(mktemp "${TMPDIR:-/tmp}/download.XXXXXX")"
  msg "Downloading ${PATH_OUT}"
  if command -v wget >/dev/null 2>&1; then
    wget -q --show-progress "${URL}" -O "${TMP_OUT}" \
      || { rm -f "${TMP_OUT}"; return 1; }
  elif command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 --retry-delay 1 --progress-bar "$URL" -o "$TMP_OUT" \
      || { rm -f "${TMP_OUT}"; return 1; }
  else
    rm -f "${TMP_OUT}"
    error "install either \"wget\" or \"curl\" to proceed"
    return 1
  fi
  # "cat" keeps the mode and owner of an existing file, unlike "mv"
  cat "${TMP_OUT}" > "${PATH_OUT}" || { rm -f "${TMP_OUT}"; return 1; }
  rm -f "${TMP_OUT}"
}

# Pull or clone a repository
fetch_git() {
  local REMOTE="$1" DESTINATION="$2"
  enforce_cmds git || { exit 1; }
  if [[ -d "${DESTINATION}/.git" ]]; then
    git -C "${DESTINATION}" pull --ff-only
  else
    git clone "${REMOTE}" "${DESTINATION}"
  fi
}

# -----------------------------------------------------------------------------
# Command verification
# -----------------------------------------------------------------------------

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

check_sudo() {
  if [ "$(id -u)" -eq 0 ] || \
    { command -v sudo >/dev/null 2>&1 && \
      sudo -n true >/dev/null 2>&1; }; then
    SUDO_ENABLED=1
  else
    SUDO_ENABLED=0
    return 1
  fi
}

safe_sudo() {
  [ -z "${SUDO_ENABLED+x}" ] && check_sudo
  [ "$SUDO_ENABLED" = "1" ] || {
    error "This operation requires sudo privileges!"
    return 1
  }
  if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

detect_pkg_mgr() {
  if command -v pacman >/dev/null 2>&1; then
    PKG_MGR=(safe_sudo pacman -S --needed)
  elif command -v apt-get >/dev/null 2>&1; then
    PKG_MGR=(safe_sudo apt-get install -y)
  else
    error "Unsupported package manager!"
    return 1
  fi
}

# Detect the current operating system
detect_os() {
  case "$OSTYPE" in
    darwin*) printf '%s\n' macos ;;
    linux*)  . /etc/os-release; printf '%s\n' "$ID" ;;
  esac
}

require_cmd() {
  local CMD="$1"
  local PKG="${2:-$1}"
  local REPLY

  # Verify whether the command exists
  command -v "$CMD" >/dev/null 2>&1 && return 0
  error "Missing required command: $CMD!"

  # Try installing the package
  if [ -z "${PKG_MGR+x}" ] || [ "${#PKG_MGR[@]}" -eq 0 ]; then
    detect_pkg_mgr || return 1
  fi
  ask REPLY "Try installing '$PKG' using ${PKG_MGR[*]}? [Y/n] "
  case "$REPLY" in
    ""|[Yy]|[Yy][Ee][Ss])
      "${PKG_MGR[@]}" "$PKG" ;;
    *)
      echo "Cannot continue without '$CMD'!"
      return 1
      ;;
  esac
}

# Enforce having certain CLI tools installed
enforce_cmds() {
  local cmd
  for cmd in "$@"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      error "Missing required command: $cmd"
      return 1
    fi
  done
}

# Retry command until it succeeds (at most 5 attempts)
retry_cmd () {
  local interrupted=0 attempt=1
  trap 'interrupted=1' INT
  until "$@"; do
    local status=$?
    if [ "$interrupted" -eq 1 ] || [ "$status" -eq 130 ]; then
      trap - INT
      return 130
    fi
    if [ "$attempt" -ge 5 ]; then
      trap - INT
      return "$status"
    fi
    attempt=$((attempt + 1))
    warning "command failed with status ${status}. Retrying..."
  done
  trap - INT
}

#------------------------------------------------------------------------------
# File editing
#------------------------------------------------------------------------------

# Check whether a file ends with a newline
file_ends_with_newline() {
  [[ ! -s "$1" ]] && return 0
  [[ "$(tail -c 1 "$1" | od -An -t x1 | tr -d ' ')" == "0a" ]]
}

# Append block of text to a file
# Block starts with a comment, ends with a horizontal line
append_block() {
  local comment="$1"
  local block="$2"
  local file="$3"
  local line footer full_block tmp block_tmp
  printf -v line '%*s' 79 ''
  footer="#${line// /-}"
  full_block="$(printf '%s\n%s\n%s\n' "$comment" "$block" "$footer")"
  touch "$file"
  # Create two temporary files
  tmp="$(mktemp "${file}.tmp.XXXXXX")" || return 1
  block_tmp="$(mktemp "${file}.block.XXXXXX")" || {
    rm -f "$tmp"; return 1
  }
  trap 'rm -f "$tmp" "$block_tmp"' RETURN
  printf '%s' "$full_block" > "$block_tmp"
  # To avoid awk failures, awk should read from a file
  if grep -qxF "$comment" "$file"; then
    awk -v start="$comment" -v end="$footer" -v block_file="$block_tmp" '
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
    ' "$file" > "$tmp" || return 1
    mv "$tmp" "$file"; tmp=""
    success "Updated block in $file: $comment"
  else
    file_ends_with_newline "$file" || printf '\n' >> "$file"
    printf '%s\n' "$full_block" >> "$file"
    success "Added block to $file: $comment"
  fi
}

#------------------------------------------------------------------------------
# Device handling
#------------------------------------------------------------------------------

# Choose an external drive on MacOS
choose_disk_macos() {
  local output_var="${1:-}"
  local title="Choose an external drive:"
  local disk info size model choice
  local -a options
  [ -n "$output_var" ] || { error "Missing output variable name"; exit 1; }
  while IFS= read -r disk; do
    info="$(diskutil info "$disk")"
    size="$(printf '%s\n' "$info" | awk -F: \
      '/Disk Size/ { sub(/^[ \t]+/, "", $2); sub(/ *\(.*/, "", $2); print $2; exit }')"
    model="$(printf '%s\n' "$info" | awk -F: \
      '/Device \/ Media Name/ { sub(/^[ \t]+/, "", $2); print $2; exit }')"
    options+=("$(printf '%s | %s | %s' "$disk" "$size" "$model")")
  done < <(diskutil list external physical | awk '/^\/dev\/disk[0-9]+/ { print $1 }')
  [ "${#options[@]}" -gt 0 ] || { error "No drives found."; exit 1; }
  single_choice choice options "$title"
  printf -v "$output_var" '%s' "${options[$choice]%% *}"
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

# Confirm whether a certain requirement
# for continuing installation is fulfilled. If not - cancel the installation.
confirm() {
  ask RESPONSE "${1} [Y/n]?"
  if [[ ${RESPONSE,,} =~ ^(n|no)$ ]]; then
    [[ -n "${2:-}" ]] && "$2" || printf "\n"
    fail "Cancelling installation!"
    unmount_drives
    exit 1
  fi
}

# Instructions for setting up Internet connection
help_internet() {
  MSG_STR="\nBefore proceeding with the installation, "
  MSG_STR+="please make sure you have a functional Internet connection.\n"
  MSG_STR+="You can either connect via an Ethernet cable or "
  MSG_STR+="establish a wireless connection.\n"
  highlight "${MSG_STR}"
  msg "To list all network interfaces, run:"
  show_code "ip link show"
  msg "To list all wireless network interfaces, use:"
  show_code "iwctl device list"
  msg "To connect to a Wi-Fi network, use:"
  show_code "iwctl station <DEVICE> connect <ESSID>"
  msg "Most often, <DEVICE> = wlan0 or <DEVICE> = wlp***."
  msg "If connection fails, check whether the interface is software-locked:"
  show_code "rfkill list"
  msg "and unblock it if necessary:"
  show_code "rfkill unblock <DEVICE-NUMBER>"
  msg "To restart the Wi-Fi driver, run:"
  show_code "rmmod iwlwifi"
  show_code "modprobe iwlwifi"
  msg "To manually test the Internet connection, use:"
  show_code "ping archlinux.org\n"
}

# Instructions for resetting the Secure Boot
help_secure_boot() {
  highlight "\nFull Secure Boot reset is recommended before using this script.\n"
  msg "To perform the reset:"
  msg "- Enter BIOS firmware (by pressing F1/F2/F10/Esc/Enter/Del at boot)"
  msg "- Navigate to the \"Security\" settings tab"
  msg "- Delete/clear all Secure Boot keys"
  msg "- (if possible) Reset Secure Boot to the \"Setup Mode\""
  msg "- Disable Secure Boot\n"
}

# Instructions for setting up the UEFI bootloader
help_uefi() {
  title "<< UEFI BOOTLOADER CONFIGURATION >>\n"
  MSG_STR="To boot into the newly installed Arch Linux, "
  MSG_STR+="its Unified Kernel Image should be added to the UEFI bootloader.\n"
  MSG_STR+="Installation script does this automatically. "
  MSG_STR+="But you might want to set up the boot order manually.\n"
  highlight "${MSG_STR}"
  msg "To list current UEFI boot options, run:"
  show_code "efibootmgr"
  msg "To configure the desired boot order, use:"
  show_code "efibootmgr --bootorder XXXX,YYYY,..."
  msg "To remove unwanted boot entries, use:"
  show_code "efibootmgr -b XXXX --delete-bootnum"
  msg "After finishing UEFI bootloader configuration, reboot into BIOS, via:"
  show_code "systemctl reboot --firmware-setup"
  # Secure Boot is only mentioned if it was configured (or no choice is known)
  if [[ "${SECURE_BOOT_MODE:-0}" -eq 0 ]]; then
    msg "In BIOS, enable Secure Boot and Boot Order Lock (if available).\n"
  else
    msg "In BIOS, enable Boot Order Lock (if available).\n"
  fi
}

# Load variables from the installation cache
load_cache() {
  [[ -f "${CACHE_FILE}" ]] || { error "installation cache is missing"; exit 1; }
  source "${CACHE_FILE}"
}

# Print the active swap device that belongs to the LVM swap volume
# (swapon may report /dev/dm-* instead of /dev/mapper/*)
find_swap() {
  local SWAP_DEV SWAP_PATH
  SWAP_DEV="$(stat -Lc '%t:%T' /dev/mapper/main-swap 2>/dev/null || true)"
  [[ -n "${SWAP_DEV}" ]] || return 1
  for SWAP_PATH in $(swapon --show=NAME --noheadings); do
    if [[ "$(stat -Lc '%t:%T' "${SWAP_PATH}" 2>/dev/null)" == \
      "${SWAP_DEV}" ]]; then
      echo "${SWAP_PATH}"
      return 0
    fi
  done
  return 1
}

# Restore LUKS container, LVM group, swap and mounts of a paused installation
restore_mounts() {
  trap trap_error EXIT ERR INT TERM
  # Open LUKS container, if closed
  cryptsetup status lvm >/dev/null 2>&1 ||
    retry_cmd cryptsetup open --type luks "${LVM}" lvm
  # Activate LVM group (does nothing if already active)
  vgchange -a y main >/dev/null
  find_swap >/dev/null || swapon "${SWAP}"
  mountpoint -q /mnt || mount "${ROOT}" /mnt
  mountpoint -q /mnt/efi || mount "${EFI}" /mnt/efi
}

# Continue an interrupted installation: repeat the failed step and all
# following steps, restoring the state of the drives first
resume() {
  load_cache
  # Without a progress record, no step has been finished
  SCRIPT_MODE=$((${LAST_DONE:--1} + 1))
  msg "Continuing from: ${STEPS[SCRIPT_MODE]}"
  if [[ "${SCRIPT_MODE}" -ge 2 ]]; then restore_mounts; fi
}

# Unmount volumes, close LVM group, close LUKS container
cleanup_mounts() {
  local RC=0
  status "Cleaning up mounts: "
  # Unmount USB drive with SSH keys
  if mountpoint -q "${USB_MNT}"; then umount "${USB_MNT}" || RC=1; fi
  # Unmount boot partition
  if mountpoint -q /mnt/efi; then umount /mnt/efi || RC=1; fi
  # Switch off swap
  local SWAP_PATH
  if SWAP_PATH="$(find_swap)"; then swapoff "$SWAP_PATH" || RC=1; fi
  # Unmount root partition
  if mountpoint -q /mnt; then umount /mnt || RC=1; fi
  # Close LVM group
  if vgs main >/dev/null 2>&1; then vgchange -a n main || RC=1; fi
  # Close LUKS container
  if cryptsetup status lvm >/dev/null 2>&1; then cryptsetup close lvm || RC=1; fi
  [[ "$RC" -eq 0 ]] && success "Drives unmounted!" || fail "Something went wrong!"
  return "$RC"
}

# Unmount drives after a cancelled or failed installation
unmount_drives() {
  trap - EXIT ERR INT TERM
  cleanup_mounts
}

# Automatically unmount drives after a failed installation
trap_error() {
  local RC=$?
  error "Installation interrupted. Attempting to unmount drives..."
  unmount_drives
  exit "$RC"
}

# -----------------------------------------------------------------------------
# Main body of the script
# -----------------------------------------------------------------------------

# Reset terminal window
# These require a virtual console, ignore failures (i.e. over SSH)
loadkeys us || true
setfont ter-132b || true

# Create a temporary file for keeping script variables
CACHE_FILE="/tmp/arch-install.cache"
# Mount point for the USB drive with SSH keys (outside of /mnt, so that
# a failure does not leave /mnt busy)
USB_MNT="/tmp/arch-install-usbkey"

# Names of installation steps (indices match SCRIPT_MODE)
STEPS=("initial checks" "disk configuration" "package installation" \
  "user configuration" "Unified Kernel Image configuration" \
  "Secure Boot and UEFI configuration")

# Prompt the user for installation mode
TITLE="\n<< WELCOME TO ARCH LINUX INSTALLATION >>"
SUBTITLE="You can either initiate the full installation, "
SUBTITLE+="continue an interrupted installation "
SUBTITLE+="(repeats the failed step and all following steps), "
SUBTITLE+="or view installation instructions."
OPTIONS=("Begin full installation (default)" \
  "Continue interrupted installation" \
  "Unmount drives after failed installation" \
  "Show instructions for establishing/testing Internet connection" \
  "Show instructions for resetting Secure Boot" \
  "Show instructions for configuring UEFI bootloader")
single_choice RESULT OPTIONS "$TITLE" "$SUBTITLE"

case "${RESULT}" in
  0) SCRIPT_MODE=0 ;;
  # Check progress of the interrupted installation, restore mounts
  1) resume ;;
  # Unmount drives
  2) unmount_drives ; exit ;;
  # Show instructions
  3) title "<< INTERNET CONFIGURATION >>" ; help_internet ; exit ;;
  4) title "<< SECURE BOOT RESET >>" ; help_secure_boot ; exit ;;
  5) help_uefi ; exit ;;
esac

# -----------------------------------------------------------------------------
# Initial checks
# -----------------------------------------------------------------------------

if [[ "$SCRIPT_MODE" -le 0 ]]; then

  # Clear cache from other installations
  rm -f "${CACHE_FILE}"

  # Prompt the user to choose a dual-boot mode
  TITLE="Arch Linux only or dual-boot?"
  SUBTITLE="You can use Arch Linux as the only OS. "
  SUBTITLE+="In this case, it will span the entire hard drive.\n"
  SUBTITLE+="Alternatively, you can install Arch Linux alongside "
  SUBTITLE+="an existing Windows installation.\n"
  SUBTITLE+="In that case, Arch Linux will span the remaining "
  SUBTITLE+="space on the hard drive."
  OPTIONS=("Arch Linux only (default)" "Dual-boot with Windows")
  single_choice RESULT OPTIONS "$TITLE" "$SUBTITLE"
  DUAL_BOOT_MODE="${RESULT}"
  echo "DUAL_BOOT_MODE=${DUAL_BOOT_MODE}" >> "${CACHE_FILE}"

  # Prompt the user to choose a machine type
  if [[ "${DUAL_BOOT_MODE}" -eq 0 ]]; then
    TITLE="Personal computer or server?"
    SUBTITLE="Installation for a personal computer includes "
    SUBTITLE+="a graphical interface and user-space applications.\n"
    SUBTITLE+="Server installation enables remote disk decryption, "
    SUBTITLE+="networking and containerization tools. "
    OPTIONS=("Personal computer (default)" "Server")
    single_choice RESULT OPTIONS "$TITLE" "$SUBTITLE"
    SERVER_MODE="${RESULT}"
  else
    SERVER_MODE="0"
  fi
  echo "SERVER_MODE=${SERVER_MODE}" >> "${CACHE_FILE}"

  # Prompt the user to choose a GPU driver
  if [[ "${SERVER_MODE}" -eq 0 ]]; then
    TITLE="Which GPU do you have?"
    SUBTITLE="An NVIDIA GPU is configured as opt-in (PRIME offload): "
    SUBTITLE+="the integrated GPU is used by default, NVIDIA - per application."
    OPTIONS=("Integrated Intel/AMD GPU only (default)" \
      "Integrated GPU + discrete NVIDIA GPU (opt-in)" "Discrete AMD GPU")
    single_choice RESULT OPTIONS "$TITLE" "$SUBTITLE"
    GPU_MODE="${RESULT}"
  else
    GPU_MODE="0"
  fi
  echo "GPU_MODE=${GPU_MODE}" >> "${CACHE_FILE}"

  # Prompt the user to choose whether to use Secure Boot
  TITLE="Secure Boot?"
  SUBTITLE="Secure Boot signs the Unified Kernel Image with your own keys "
  SUBTITLE+="and enrolls them in the firmware (requires Setup Mode).\n"
  SUBTITLE+="Without it, the Unified Kernel Image is left unsigned."
  OPTIONS=("Enable Secure Boot (default)" "Skip Secure Boot")
  single_choice RESULT OPTIONS "$TITLE" "$SUBTITLE"
  SECURE_BOOT_MODE="${RESULT}"
  echo "SECURE_BOOT_MODE=${SECURE_BOOT_MODE}" >> "${CACHE_FILE}"

  # Clear CLI output
  title "<< PRE-INSTALLATION CHECKS >>\n"

  # Check that system is booted in UEFI mode
  status "Checking UEFI boot mode: "
  COUNT=$(ls /sys/firmware/efi/efivars 2>/dev/null | grep -c '.' || true)
  if [[ "${COUNT}" -eq 0 ]]; then
    fail "FAILED!"
    MSG_STR="Before proceeding with the installation, "
    MSG_STR+="please make sure the system is booted in UEFI mode."
    msg "${MSG_STR}"
    highlight "This setting can be configured in BIOS."
    exit 1
  else
    success "SUCCESS!"
  fi

  # Check whether Secure Boot is disabled (needed for key enrollment)
  if [[ "${SECURE_BOOT_MODE}" -eq 0 ]]; then
    MSG_STR="\nVerifying Secure Boot status. "
    MSG_STR+="The output should contain: disabled (setup)."
    highlight "${MSG_STR}"
    bootctl status --no-pager 2>/dev/null | grep --color "Secure Boot" || true
    confirm "Did you reset and disable Secure Boot" help_secure_boot
  fi

  # Test Internet connection
  status "\nTesting Internet connection (takes few seconds): "
  if ping -w 5 archlinux.org &>/dev/null; then
    success "SUCCESS!"
    timedatectl set-ntp true
  else
    fail "FAILED!"
    help_internet
    exit 1
  fi

  # Check system clock synchronization
  title "Checking time synchronization:"
  timedatectl status | grep -E 'Local time|synchronized'
  confirm "Is system time correct and synchronized"

  # Detect CPU vendor
  if grep -q AuthenticAMD /proc/cpuinfo; then
    MICROCODE=amd-ucode
  else
    MICROCODE=intel-ucode
  fi
  echo "MICROCODE=${MICROCODE}" >> "${CACHE_FILE}"
  echo "LAST_DONE=0" >> "${CACHE_FILE}"

fi

# -----------------------------------------------------------------------------
# Disk configuration
# -----------------------------------------------------------------------------

if [[ "$SCRIPT_MODE" -le 1 ]]; then

  # Choose the target drive
  TITLE="\n<< DISK CONFIGURATION >>"
  SUBTITLE="Choose a target drive for the installation "
  SUBTITLE+="(entire block device, not a partition):"
  # Keep the drive that was already partitioned (dual-boot), if continuing
  if [[ -z "${PARTITIONED:-}" ]]; then
    choose_disk_linux DISK "${TITLE}" "${SUBTITLE}"
    echo "DISK=${DISK}" >> "${CACHE_FILE}"
  fi

  # Partition the target drive
  if [[ "${DUAL_BOOT_MODE}" -eq 1 && -z "${PARTITIONED:-}" ]]; then
    # Partitions created by a previous attempt are re-created
    mapfile -t OLD_PARTS < <(sgdisk -p "${DISK}" | awk \
      'NF == 7 && ($7 == "LINEFI" || $7 == "LVM") { print $1 }')
    NPART=$(sgdisk -p "${DISK}" | grep -cE '^\s+[0-9]+' || true)
    NPART=$((NPART - ${#OLD_PARTS[@]}))
    # Windows creates 4 partitions, including an EFI boot partition.
    # Arch Linux requires 2 partitions: an EFI partition and an LVM pool.
    # Second EFI partition is recommended to prevent Windows Update
    # from messing up Arch Linux boot images.
    if [[ "${NPART}" -ne 4 ]]; then
      error "expected 4 Windows partitions on ${DISK}, found ${NPART}"
      exit 1
    fi
    MSG_STR="Proceeding will add two partitions to ${RED}${DISK}${BLUE} "
    MSG_STR+="without touching Windows partitions. Do you agree"
    confirm "${MSG_STR}"
    for NUM in "${OLD_PARTS[@]}"; do
      sgdisk -d "${NUM}" "${DISK}" &>/dev/null
    done
    sgdisk "${DISK}" \
      -n 5:0:+4096M -t 5:ef00 -c 5:LINEFI \
      -n 6:0:0 -t 6:8e00 -c 6:LVM &>/dev/null
    echo "PARTITIONED=1" >> "${CACHE_FILE}"
  elif [[ "${DUAL_BOOT_MODE}" -eq 0 ]]; then
    MSG_STR="Proceeding will erase all data on "
    MSG_STR+="${RED}${DISK}${BLUE}. Do you agree"
    confirm "${MSG_STR}"
    wipefs -af "${DISK}" &>/dev/null
    sgdisk "${DISK}" -Zo -I \
      -n 1:0:4096M -t 1:ef00 -c 1:LINEFI \
      -n 2:0:0 -t 2:8e00 -c 2:LVM &>/dev/null
  fi
  highlight "\nCurrent partition table:" && sgdisk -p "${DISK}"
  confirm "Do you want to proceed with the installation"

  title "\n<< FULL-DISK ENCRYPTION >>\n"

  # Notify kernel about filesystem changes and fetch partition labels
  highlight "Updating information about disk partitions, please wait."
  partprobe "${DISK}" ; udevadm settle
  EFI="$(lsblk -nrpo NAME,PARTLABEL "${DISK}" | awk '$2 == "LINEFI" { print $1; exit }')"
  LVM="$(lsblk -nrpo NAME,PARTLABEL "${DISK}" | awk '$2 == "LVM" { print $1; exit }')"
  echo "EFI=${EFI}" >> "${CACHE_FILE}"
  echo "LVM=${LVM}" >> "${CACHE_FILE}"

  # Set up LUKS encryption for the LVM partition
  MSG_STR="Setting up a LUKS-encrypted container on the LVM partition. "
  MSG_STR+="You will be prompted for a password."
  highlight "${MSG_STR}"
  modprobe dm-crypt
  retry_cmd cryptsetup luksFormat --cipher=aes-xts-plain64 \
    --key-size=512 --verify-passphrase "${LVM}"
  MSG_STR="\nOpening the newly created LUKS container. "
  MSG_STR+="Please, re-enter the chosen password."
  highlight "${MSG_STR}"
  retry_cmd cryptsetup open --type luks "${LVM}" lvm
  MAP_LVM="/dev/mapper/lvm"
  echo "MAP_LVM=${MAP_LVM}" >> "${CACHE_FILE}"
  trap trap_error EXIT ERR INT TERM

  # Create LVM volumes, format and mount partitions
  highlight "\nCreating and mounting filesystems:"
  pvcreate "${MAP_LVM}" && vgcreate main "${MAP_LVM}"
  # Swap size: RAM (rounded up to GiB, MemTotal excludes reserved memory) + 2G
  MEM_KB="$(awk '/^MemTotal/ { print $2 }' /proc/meminfo)"
  SWAP_GB=$(((MEM_KB + 1048575) / 1048576 + 2))
  lvcreate -L"${SWAP_GB}G" main -n swap
  lvcreate -l 100%FREE main -n root
  SWAP="/dev/mapper/main-swap"
  ROOT="/dev/mapper/main-root"
  echo "SWAP=${SWAP}" >> "${CACHE_FILE}"
  echo "ROOT=${ROOT}" >> "${CACHE_FILE}"
  mkfs.fat -F 32 "${EFI}" &>/dev/null
  mkfs.ext4 "${ROOT}" &>/dev/null
  mkswap "${SWAP}" && swapon "${SWAP}"
  mount "${ROOT}" /mnt
  mkdir /mnt/efi
  mount "${EFI}" /mnt/efi

  # Get partition UUID's. Note that "mkfs" resets UUID.
  # Low-level probing (-p) bypasses the blkid cache, which is stale after mkfs
  EFI_UUID="$(blkid -p -s UUID -o value "${EFI}")"
  LVM_UUID="$(blkid -p -s UUID -o value "${LVM}")"
  SWAP_UUID="$(blkid -p -s UUID -o value "${SWAP}")"
  ROOT_UUID="$(blkid -p -s UUID -o value "${ROOT}")"
  # EFI_UUID="$(lsblk ${DISK} -o UUID,PARTLABEL | grep LINEFI | cut -d " " -f1)"
  # LVM_UUID="$(lsblk ${DISK} -o UUID,PARTLABEL | grep LVM | cut -d " " -f1)"
  # SWAP_UUID="$(lsblk ${DISK} -o UUID,NAME | grep main-swap | cut -d " " -f1)"
  # ROOT_UUID="$(lsblk ${DISK} -o UUID,NAME | grep main-root | cut -d " " -f1)"

  # Caching variables (others are cached earlier)
  echo "EFI_UUID=${EFI_UUID}" >> "${CACHE_FILE}"
  echo "LVM_UUID=${LVM_UUID}" >> "${CACHE_FILE}"
  echo "SWAP_UUID=${SWAP_UUID}" >> "${CACHE_FILE}"
  echo "ROOT_UUID=${ROOT_UUID}" >> "${CACHE_FILE}"
  echo "LAST_DONE=1" >> "${CACHE_FILE}"
  confirm "Do you want to proceed with the installation"

fi

# -----------------------------------------------------------------------------
# Package installation
# -----------------------------------------------------------------------------

if [[ "$SCRIPT_MODE" -le 2 ]]; then

  title "\n<< PACKAGE INSTALLATION >>\n"

  # Provide instructions for updating pacman keys
  highlight "Is your USB installation medium too old?"
  MSG_STR="If you have created the USB installation medium several months ago, "
  MSG_STR+="package manager keys may have become outdated.\n"
  MSG_STR+="In this case, the next operation will fail. "
  MSG_STR+="If this happens, update pacman keys, by running:"
  msg "${MSG_STR}"
  show_code "pacman-key --refresh-keys"
  msg "This operation takes few minutes, hence it is disabled by default."
  confirm "Did you read the above information"

  # Optimize pacman
  highlight "\nLooking up fastest download mirrors, please wait and ignore warnings."
  # Enable parallel downloads for pacstrap
  sed -i 's,^#\?ParallelDownloads.*,ParallelDownloads = 25,' /etc/pacman.conf
  # Find fastest pacman mirrors
  reflector --country Austria,Germany --latest 15 --protocol https \
    --sort rate --save /etc/pacman.d/mirrorlist
  # Update pacman cache
  pacman -Sy

  # Create a list of packages
  PKGS=()
  # Base Arch Linux system
  PKGS+=(base base-devel linux)
  # Device firmware
  PKGS+=(linux-firmware linux-firmware-qlogic linux-firmware-liquidio)
  PKGS+=(linux-firmware-mellanox linux-firmware-nfp)
  PKGS+=(sof-firmware alsa-firmware "${MICROCODE}")
  # UEFI and Secure Boot tools
  PKGS+=(efibootmgr fwupd)
  [[ "${SECURE_BOOT_MODE}" -eq 0 ]] && PKGS+=(sbctl)
  # Logical volumes support
  PKGS+=(lvm2)
  # Documentation
  PKGS+=(man-db man-pages texinfo)
  # CLI tools
  PKGS+=(zsh audit tmux neovim btop git go jq rsync powertop fdupes bat)
  # CLI fonts
  PKGS+=(terminus-font)
  # Networking tools
  PKGS+=(networkmanager wpa_supplicant ufw iptables-nft)
  # Hardening tools
  PKGS+=(apparmor)
  # Software for a personal computer:
  if [[ "${SERVER_MODE}" -eq 0 ]]; then
    # GNOME desktop environment - base packages
    PKGS+=(gdm gnome-control-center gnome-terminal)
    PKGS+=(wl-clipboard gnome-keyring xdg-desktop-portal)
    # xdg-desktop-portal-gnome installs:
    # wayland, nautilus, xdg-user-dirs-gtk, xdg-desktop-portal-gtk
    PKGS+=(xdg-desktop-portal-gnome)
    PKGS+=(network-manager-applet)
    # Audio: pipewire is installed as dependency of gdm -> mutter
    PKGS+=(pipewire-pulse pipewire-alsa pipewire-jack)
    # Graphic splash screen for luks decryption
    PKGS+=(plymouth)
    # Fonts.
    PKGS+=(adobe-source-code-pro-fonts otf-montserrat)
    PKGS+=(adobe-source-sans-fonts adobe-source-serif-fonts)
    PKGS+=(adobe-source-han-sans-otc-fonts adobe-source-han-serif-otc-fonts)
    PKGS+=(ttf-sourcecodepro-nerd)
    # Flatpak: tools for sandboxing applications
    PKGS+=(flatpak)
  fi
  # Intel/AMD iGPU drivers (default)
  if [[ "${MICROCODE}" = "intel-ucode" ]]; then
    PKGS+=(mesa vulkan-intel)
  else
    PKGS+=(mesa vulkan-radeon)
  fi
  # NVIDIA dGPU drivers (if requested)
  # nvidia-prime provides "prime-run", switcheroo-control - GNOME integration
  if [[ "${GPU_MODE}" -eq 1 ]]; then
    PKGS+=(nvidia-open nvidia-prime switcheroo-control)
  fi
  # AMD dGPU drivers (if requested)
  if [[ "${GPU_MODE}" -eq 2 ]]; then
    PKGS+=(vulkan-radeon)
  fi
  # Server software (if requested)
  if [[ "${SERVER_MODE}" -eq 1 ]]; then
    # Minimalistic SSH server implementation, good for initramfs
    PKGS+=(dropbear)
  fi

  # Install packages to the / (root) partition
  retry_cmd pacstrap -K /mnt "${PKGS[@]}"
  success "Basic packages installed successfully!"
  confirm "Do you want to proceed with the installation"

  # Enable daemons
  systemctl enable ufw.service --root=/mnt &>/dev/null
  systemctl enable auditd.service --root=/mnt &>/dev/null
  systemctl enable NetworkManager --root=/mnt &>/dev/null
  systemctl enable wpa_supplicant.service --root=/mnt &>/dev/null
  systemctl enable systemd-resolved.service --root=/mnt &>/dev/null
  systemctl enable systemd-timesyncd.service --root=/mnt &>/dev/null
  systemctl enable apparmor.service --root=/mnt &>/dev/null
  if [[ "${SERVER_MODE}" -eq 0 ]]; then
    systemctl enable bluetooth --root=/mnt &>/dev/null
    systemctl enable gdm.service --root=/mnt &>/dev/null
  fi
  if [[ "${GPU_MODE}" -eq 1 ]]; then
    systemctl enable nvidia-suspend.service --root=/mnt &>/dev/null
    systemctl enable nvidia-hibernate.service --root=/mnt &>/dev/null
    systemctl enable nvidia-resume.service --root=/mnt &>/dev/null
    systemctl enable switcheroo-control.service --root=/mnt &>/dev/null
  fi

  # Mask unused services
  systemctl mask 'systemd-pcrlogin@.service' --root=/mnt &>/dev/null
  if [[ "${SERVER_MODE}" -eq 0 ]]; then
    systemctl mask geoclue.service --root=/mnt &>/dev/null
    systemctl mask org.gnome.SettingsDaemon.Wacom.service --root=/mnt &>/dev/null
    systemctl mask org.gnome.SettingsDaemon.Smartcard.service --root=/mnt &>/dev/null
  fi
  echo "LAST_DONE=2" >> "${CACHE_FILE}"

fi

# -----------------------------------------------------------------------------
# User configuration
# -----------------------------------------------------------------------------

if [[ "$SCRIPT_MODE" -le 3 ]]; then

  title "\n<< USER AND ROOT USER CONFIGURATION >>\n"

  # Set hostname
  ask HOST_NAME "Choose a hostname (name of this computer):"
  echo "${HOST_NAME}" > /mnt/etc/hostname
  MSG_STR="127.0.0.1   localhost\n"
  MSG_STR+="::1         localhost\n"
  MSG_STR+="127.0.1.1   ${HOST_NAME}.localdomain   ${HOST_NAME}"
  echo -e "${MSG_STR}" > /mnt/etc/hosts

  # Set up locale
  echo "en_IE.UTF-8 UTF-8"  > /mnt/etc/locale.gen
  echo "LANG=en_IE.UTF-8" > /mnt/etc/locale.conf
  echo -e "KEYMAP=us\nFONT=ter-132b" > /mnt/etc/vconsole.conf
  arch-chroot /mnt locale-gen &>/dev/null

  # Set up the timezone
  arch-chroot /mnt ln -sf /usr/share/zoneinfo/Europe/Berlin /etc/localtime
  # Windows keeps the hardware clock in local time, make Linux do the same
  if [[ "${DUAL_BOOT_MODE}" -eq 1 ]]; then
    echo -e "0.0 0 0.0\n0\nLOCAL" > /mnt/etc/adjtime
  fi

  # Prepare initramfs SSH access for server installations
  if [[ "${SERVER_MODE}" -eq 1 ]]; then

    TITLE="\n<< SSH KEY LOCATION >>"
    SUBTITLE="Choose the installation USB drive "
    SUBTITLE+="(entire block device, not a partition):"
    choose_disk_linux USB_DISK "${TITLE}" "${SUBTITLE}"
    echo "USB_DISK=${USB_DISK}" >> "${CACHE_FILE}"

    USB_PART="$(lsblk -nrpo NAME,PARTNUM "${USB_DISK}" | awk '$2 == "3" { print $1; exit }')"
    [[ -n "${USB_PART}" ]] || {
      error "partition 3 is missing on ${USB_DISK}"
      exit 1
    }

    mkdir -p "${USB_MNT}"
    mount "${USB_PART}" "${USB_MNT}"
    mkdir -p /mnt/etc/dropbear/initramfs
    mkdir -p /mnt/etc/initcpio/install
    mkdir -p /mnt/etc/systemd/network /mnt/etc/systemd/system

    KEY_FILE="$(find "${USB_MNT}" -maxdepth 2 \
      \( -name authorized_keys -o -name '*.pub' \) | head -n 1)"
    [[ -n "${KEY_FILE}" ]] || {
      error "no public key found on ${USB_PART}"
      exit 1
    }
    KEY_LINE="$(grep -m1 '^ssh-ed25519 ' "${KEY_FILE}" || true)"
    [[ -n "${KEY_LINE}" ]] || {
      error "ed25519 public key not found in ${KEY_FILE}"
      exit 1
    }
    MSG_STR="no-port-forwarding,no-agent-forwarding,no-X11-forwarding "
    MSG_STR+="${KEY_LINE}"
    echo "${MSG_STR}" > /mnt/etc/dropbear/initramfs/authorized_keys
    umount "${USB_MNT}"

    title "\n<< INITRAMFS NETWORK CONFIGURATION >>"
    INITRD_ADDRESS="192.168.1.50/24"
    INITRD_GATEWAY="192.168.1.1"
    INITRD_DNS="${INITRD_GATEWAY}"
    echo "INITRD_ADDRESS=${INITRD_ADDRESS}" >> "${CACHE_FILE}"
    echo "INITRD_GATEWAY=${INITRD_GATEWAY}" >> "${CACHE_FILE}"
    echo "INITRD_DNS=${INITRD_DNS}" >> "${CACHE_FILE}"

    MSG_STR="[Match]\n"
    MSG_STR+="Name=en* eth*\n\n"
    MSG_STR+="[Network]\n"
    MSG_STR+="Address=${INITRD_ADDRESS}\n"
    MSG_STR+="Gateway=${INITRD_GATEWAY}\n"
    MSG_STR+="DNS=${INITRD_DNS}\n"
    MSG_STR+="IPv6AcceptRA=no\n"
    MSG_STR+="LinkLocalAddressing=no"
    echo -e "${MSG_STR}" > /mnt/etc/systemd/network/20-initrd-wired.network

    MSG_STR="[Unit]\n"
    MSG_STR+="Description=Dropbear SSH server for initramfs unlock\n"
    MSG_STR+="DefaultDependencies=no\n"
    MSG_STR+="Wants=systemd-networkd.service\n"
    MSG_STR+="After=systemd-networkd.service\n"
    MSG_STR+="Before=cryptsetup.target remote-cryptsetup.target initrd-root-device.target\n"
    MSG_STR+="ConditionPathExists=/etc/dropbear/initramfs/authorized_keys\n\n"
    MSG_STR+="[Service]\n"
    MSG_STR+="Type=simple\n"
    MSG_STR+="ExecStart=/usr/bin/dropbear -R -E -F -p 23748 "
    MSG_STR+="-s -j -k -I 300 -D /etc/dropbear/initramfs "
    MSG_STR+="-r /etc/dropbear/initramfs/dropbear_host_key "
    MSG_STR+="-c \"/usr/bin/systemd-tty-ask-password-agent --query\"\n"
    MSG_STR+="KillMode=process\n\n"
    MSG_STR+="[Install]\n"
    MSG_STR+="WantedBy=initrd.target"
    echo -e "${MSG_STR}" > /mnt/etc/systemd/system/dropbear-initramfs.service

    MSG_STR="build() {\n"
    MSG_STR+="  if ! declare -F add_systemd_unit >/dev/null; then\n"
    MSG_STR+="    echo \"dropbear hook requires the systemd hook\" >&2\n"
    MSG_STR+="    return 1\n"
    MSG_STR+="  fi\n"
    MSG_STR+="  add_binary /usr/bin/dropbear\n"
    MSG_STR+="  add_binary /usr/bin/systemd-tty-ask-password-agent\n"
    MSG_STR+="  add_file /etc/dropbear/initramfs/authorized_keys\n"
    MSG_STR+="  add_file /etc/dropbear/initramfs/dropbear_host_key\n"
    MSG_STR+="  add_file /etc/systemd/network/20-initrd-wired.network\n"
    MSG_STR+="  add_systemd_unit dropbear-initramfs.service\n"
    MSG_STR+="  add_systemd_unit systemd-networkd.service\n"
    MSG_STR+="  add_systemd_unit systemd-networkd.socket\n"
    MSG_STR+="  add_symlink /etc/systemd/system/initrd.target.wants/dropbear-initramfs.service "
    MSG_STR+="../dropbear-initramfs.service\n"
    MSG_STR+="}\n\n"
    MSG_STR+="help() {\n"
    MSG_STR+="  cat <<HELP\n"
    MSG_STR+="Dropbear SSH server for initramfs remote unlocking\n"
    MSG_STR+="HELP\n"
    MSG_STR+="}\n"
    echo -e "${MSG_STR}" > /mnt/etc/initcpio/install/dropbear

    chmod +x /mnt/etc/initcpio/install/dropbear
    arch-chroot /mnt dropbearkey -t ed25519 \
      -f /etc/dropbear/initramfs/dropbear_host_key &>/dev/null
  fi

  # Set up users
  title "Choose a password for the root user:"
  retry_cmd arch-chroot /mnt passwd
  ask RESPONSE "Choose a username for the admin user:" && ADMIN_USER="${RESPONSE}"
  ask RESPONSE "Choose a username for the normal user:" && STANDARD_USER="${RESPONSE}"
  arch-chroot /mnt id "${ADMIN_USER}" &>/dev/null ||
    arch-chroot /mnt useradd -m -G wheel -s /bin/zsh "${ADMIN_USER}"
  arch-chroot /mnt id "${STANDARD_USER}" &>/dev/null ||
    arch-chroot /mnt useradd -m -s /bin/zsh "${STANDARD_USER}"
  title "Choose a password for ${ADMIN_USER}:"
  retry_cmd arch-chroot /mnt passwd "${ADMIN_USER}"
  title "Choose a password for ${STANDARD_USER}:"
  retry_cmd arch-chroot /mnt passwd "${STANDARD_USER}"
  sed -i 's/# \(%wheel ALL=(ALL\(:ALL\|\)) ALL\)/\1/g' /mnt/etc/sudoers
  if [[ "${SERVER_MODE}" -eq 0 ]]; then
    MSG_STR="[daemon]\n"
    MSG_STR+="WaylandEnable=True\n"
    MSG_STR+="AutomaticLoginEnable=True\n"
    MSG_STR+="AutomaticLogin=${STANDARD_USER}"
    echo -e "${MSG_STR}" > /mnt/etc/gdm/custom.conf
  fi

  # Download dotfiles once (to root's home), then copy them to the users
  download "${URL_REPO}/lib/dotfiles/.zshrc" /mnt/root/.zshrc
  download "${URL_REPO}/lib/dotfiles/.bashrc" /mnt/root/.bashrc
  for USER_DIR in "/mnt/home/${ADMIN_USER}" "/mnt/home/${STANDARD_USER}"; do
    cp /mnt/root/.zshrc /mnt/root/.bashrc "${USER_DIR}/"
  done
  arch-chroot /mnt chown -R "${ADMIN_USER}:${ADMIN_USER}" "/home/${ADMIN_USER}"
  arch-chroot /mnt chown -R "${STANDARD_USER}:${STANDARD_USER}" "/home/${STANDARD_USER}"
  arch-chroot /mnt chsh -s /bin/zsh root

  # Set up environment variables
  MSG_STR="EDITOR=nvim\n"
  MSG_STR+="VISUAL=nvim\n"
  MSG_STR+="# Choose Wayland by default.\n"
  MSG_STR+="QT_QPA_PLATFORM=wayland;xcb\n"
  MSG_STR+="ELECTRON_OZONE_PLATFORM_HINT=auto"
  echo -e "${MSG_STR}" > /mnt/etc/environment

  if [[ "${SERVER_MODE}" -eq 0 ]]; then
    # Configure Plymouth theme
    echo -e "[Daemon]\nTheme=bgrt\nShowDelay=0" \
      > /mnt/etc/plymouth/plymouthd.conf
    # Create default directory for PulseAudio. (to avoid journalctl warning)
    mkdir -p /mnt/etc/pulse/default.pa.d
  fi
  # Enable parallel downloads in pacman.
  sed -i 's,^#\?ParallelDownloads.*,ParallelDownloads = 25,' /mnt/etc/pacman.conf
  # Enable colors in pacman.
  sed -i "s,#Color,Color,g" /mnt/etc/pacman.conf
  # Enable AppArmor cache.
  sed -i "s,#write-cache,write-cache,g" /mnt/etc/apparmor/parser.conf
  # Enable firewall (default policy: deny incoming, allow outgoing).
  sed -i 's,^ENABLED=.*,ENABLED=yes,' /mnt/etc/ufw/ufw.conf
  # IPv6 is disabled in the kernel, so the firewall must not manage it.
  sed -i 's,^IPV6=.*,IPV6=no,' /mnt/etc/default/ufw
  echo "LAST_DONE=3" >> "${CACHE_FILE}"
  confirm "Do you want to proceed with the installation"

fi

# -----------------------------------------------------------------------------
# Unified Kernel Image configuration
# -----------------------------------------------------------------------------

if [[ "$SCRIPT_MODE" -le 4 ]]; then

  title "\n<< UNIFIED KERNEL IMAGE CREATION >>\n"

  # Configure disk mapping during decryption
  MSG_STR="lvm UUID=${LVM_UUID} - luks,password-echo=no,"
  MSG_STR+="x-systemd.device-timeout=0,timeout=0,no-read-workqueue,"
  MSG_STR+="no-write-workqueue,discard"
  echo -e "${MSG_STR}" > /mnt/etc/crypttab.initramfs

  # Configure disk mapping after decryption
  MSG_STR="UUID=${EFI_UUID}    /efi   vfat    "
  MSG_STR+="defaults,fmask=0077,dmask=0077   0    0\n"
  MSG_STR+="UUID=${ROOT_UUID}   /      ext4    "
  MSG_STR+="defaults                         0    0\n"
  MSG_STR+="UUID=${SWAP_UUID}   none   swap    "
  MSG_STR+="defaults                         0    0\n"
  echo -e "${MSG_STR}" > /mnt/etc/fstab

  # Change mkinitcpio hooks
  #MSG_STR="s,HOOKS=(base udev autodetect microcode modconf kms keyboard "
  #MSG_STR+="keymap consolefont block filesystems fsck),HOOKS=(base systemd "
  #MSG_STR+="keyboard autodetect microcode modconf kms sd-vconsole block "
  #if [ "${SERVER_MODE}" -eq 1 ]; then
  #  MSG_STR+="dropbear sd-encrypt lvm2 filesystems fsck),g"
  #else
  #  MSG_STR+="plymouth sd-encrypt lvm2 filesystems fsck),g"
  #fi
  #sed -i "${MSG_STR}" /mnt/etc/mkinitcpio.conf

  # Change mkinitcpio hooks
  HOOKS=(base systemd keyboard autodetect microcode modconf kms sd-vconsole block)
  [[ "${SERVER_MODE}" -eq 1 ]] && HOOKS+=(dropbear) || HOOKS+=(plymouth)
  HOOKS+=(sd-encrypt lvm2 filesystems fsck)
  HOOKS_LINE="HOOKS=(${HOOKS[*]})"
  if grep -qE '^[[:space:]]*HOOKS=' /mnt/etc/mkinitcpio.conf; then
    sed -i -E "s|^[[:space:]]*HOOKS=.*|${HOOKS_LINE}|" /mnt/etc/mkinitcpio.conf
  else
    printf '\n%s\n' "${HOOKS_LINE}" >> /mnt/etc/mkinitcpio.conf
  fi

  # NVIDIA modules are not added to initramfs: the integrated GPU drives
  # the display, NVIDIA is loaded after boot (opt-in)
  if [[ "${GPU_MODE}" -ne 1 ]]; then
    # Prevent NVIDIA modules from being auto-loaded on non-NVIDIA systems
    MSG_STR="blacklist nvidia\n"
    MSG_STR+="blacklist nvidia_drm\n"
    MSG_STR+="blacklist nvidia_modeset\n"
    MSG_STR+="blacklist nvidia_uvm\n"
    MSG_STR+="blacklist nouveau"
    echo -e "${MSG_STR}" > /mnt/etc/modprobe.d/disable-nvidia.conf
  fi

  # Create Unified Kernel Image
  title "Creating Unified Kernel Image:"
  # Kernel parameters: disk mapping
  CMDLINE="root=UUID=${ROOT_UUID} resume=UUID=${SWAP_UUID} rw "
  # LUKS container is opened via crypttab.initramfs (sd-encrypt hook),
  # "cryptdevice=" is only used by the legacy "encrypt" hook
  #CMDLINE+="cryptdevice=UUID=${LVM_UUID}:main rw "
  # Fallback image should contain minimal amount of kernel parameters
  echo "${CMDLINE}" > /mnt/etc/kernel/cmdline_fallback
  # Kernel parameters: NVIDIA drivers
  if [[ "${GPU_MODE}" -eq 1 ]]; then
    CMDLINE+="nvidia_drm.modeset=1 nvidia_drm.fbdev=1 "
    MSG_STR="options nvidia NVreg_PreserveVideoMemoryAllocations=1 "
    MSG_STR+="NVreg_TemporaryFilePath=/var/tmp "
    # Let the idle NVIDIA GPU power off (Turing and newer)
    MSG_STR+="NVreg_DynamicPowerManagement=0x02"
    echo "${MSG_STR}" > /mnt/etc/modprobe.d/nvidia-power-management.conf
    MSG_STR='ACTION=="bind", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", '
    MSG_STR+='ATTR{class}=="0x03[02]000", TEST=="power/control", '
    MSG_STR+='ATTR{power/control}="auto"\n'
    MSG_STR+='ACTION=="unbind", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", '
    MSG_STR+='ATTR{class}=="0x03[02]000", TEST=="power/control", '
    MSG_STR+='ATTR{power/control}="on"'
    echo -e "${MSG_STR}" > /mnt/etc/udev/rules.d/80-nvidia-pm.rules
  fi
  # Kernel parameters: LUKS splash screen
  if [[ "${SERVER_MODE}" -eq 0 ]]; then
    CMDLINE+="quiet splash "
  fi
  # Kernel parameters: Audit framework
  CMDLINE+="audit=1 "
  # Kernel parameters: AppArmor
  CMDLINE+="lsm=landlock,lockdown,yama,integrity,apparmor,bpf "
  CMDLINE+="apparmor=1 security=apparmor "
  # Kernel parameters: lockdown (blocks unsigned modules, incl. NVIDIA)
  [[ "${GPU_MODE}" -ne 1 ]] && CMDLINE+="lockdown=integrity "
  # Kernel parameters: mitigations against CPU vulnerabilities
  CMDLINE+="mitigations=auto "
  # Kernel parameters: disable IPv6
  CMDLINE+="ipv6.disable=1 "
  echo "${CMDLINE}" > /mnt/etc/kernel/cmdline
  # Create mkinitcpio preset
  MSG_STR="ALL_config=\"/etc/mkinitcpio.conf\"\n"
  MSG_STR+="ALL_kver=\"/boot/vmlinuz-linux\"\n"
  MSG_STR+="PRESETS=('default' 'fallback')\n"
  MSG_STR+="default_uki=\"/efi/EFI/Linux/arch-linux.efi\"\n"
  MSG_STR+="fallback_options=\"-S autodetect --cmdline /etc/kernel/cmdline_fallback\"\n"
  MSG_STR+="fallback_uki=\"/efi/EFI/Linux/arch-linux-fallback.efi\""
  echo -e "${MSG_STR}" > /mnt/etc/mkinitcpio.d/linux.preset
  # Generate UKI
  mkdir -p /mnt/efi/EFI/Linux && arch-chroot /mnt mkinitcpio -P
  # Remove exposed initramfs files.
  rm /mnt/efi/initramfs-*.img &>/dev/null || true
  rm /mnt/boot/initramfs-*.img &>/dev/null || true
  echo "LAST_DONE=4" >> "${CACHE_FILE}"
  confirm "Do you want to proceed with the installation"

fi

# -----------------------------------------------------------------------------
# Secure Boot and UEFI configuration
# -----------------------------------------------------------------------------

if [[ "$SCRIPT_MODE" -le 5 ]]; then

  title "\n<< SECURE BOOT AND UEFI CONFIGURATION >>\n"

  # Configure Secure Boot
  if [[ "${SECURE_BOOT_MODE}" -eq 0 ]]; then
    highlight "Configuring Secure Boot:"
    highlight "This operation may display some errors, ignore them unless the script fails."
    # In some cases, the following command is required before enrolling keys:
    # chattr -i /sys/firmware/efi/efivars/{KEK,db}* || true
    # Create Secure Boot keys
    if [[ -z "${KEYS_CREATED:-}" ]]; then
      arch-chroot /mnt sbctl create-keys
      echo "KEYS_CREATED=1" >> "${CACHE_FILE}"
    fi
    # Enroll Secure Boot keys
    # Windows requires Microsoft keys. Otherwise, use them only as a fallback
    if [[ -z "${KEYS_ENROLLED:-}" ]]; then
      if [[ "${DUAL_BOOT_MODE}" -eq 1 ]]; then
        arch-chroot /mnt sbctl enroll-keys --microsoft
      else
        arch-chroot /mnt sbctl enroll-keys ||
          arch-chroot /mnt sbctl enroll-keys --microsoft
      fi
      echo "KEYS_ENROLLED=1" >> "${CACHE_FILE}"
    fi
    # Sign UKIs using Secure Boot keys
    arch-chroot /mnt sbctl sign --save /efi/EFI/Linux/arch-linux.efi
    arch-chroot /mnt sbctl sign --save /efi/EFI/Linux/arch-linux-fallback.efi
    confirm "Do you want to proceed with the installation"
  fi
  # Create UEFI boot entries
  title "\nCreating UEFI boot entries:"
  if [[ "${DUAL_BOOT_MODE}" -eq 0 ]]; then PART_NUM=1; else PART_NUM=5; fi
  if [[ -z "${UEFI_ENTRIES:-}" ]]; then
    efibootmgr --create --disk "${DISK}" --part "${PART_NUM}" \
      --label "Arch Linux" --loader "EFI\\Linux\\arch-linux.efi"
    efibootmgr --create --disk "${DISK}" --part "${PART_NUM}" \
      --label "Arch Linux (fallback)" \
      --loader "EFI\\Linux\\arch-linux-fallback.efi"
    echo "UEFI_ENTRIES=1" >> "${CACHE_FILE}"
  fi
  success "UEFI boot entries successfully created!"
  confirm "Finish the installation"
  # Finish the installation.
  clear ; success "<< Arch Linux installation completed!>>\n"
  efibootmgr
  help_uefi

fi

# Unmount partitions, close LUKS container
unmount_drives
# Installation is finished, nothing to continue
rm -f "${CACHE_FILE}"

# -----------------------------------------------------------------------------
