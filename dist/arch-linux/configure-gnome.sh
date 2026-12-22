#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script configures GNOME desktop environment.
# It includes:
# - GNOME applications
# - GNOME Shell configuration
# - appindicators and dash-to-panel GNOME extensions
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
download() {
  local URL="${1:-}"
  [[ -n "$URL" ]] || bad_arg "${FUNCNAME[0]}" "URL"
  local PATH_OUT="${2:-}"
  [[ -n "$PATH_OUT" ]] || bad_arg "${FUNCNAME[0]}" "PATH_OUT"
  msg "Downloading ${PATH_OUT}"
  if command -v wget >/dev/null 2>&1; then
    wget -q --show-progress "${URL}" -O "${PATH_OUT}" \
      || { rm -f "${PATH_OUT}"; return 1; }
  elif command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 --retry-delay 1 --progress-bar "$URL" -o "$PATH_OUT" \
      || { rm -f "${PATH_OUT}"; return 1; }
  else
    error "install either \"wget\" or \"curl\" to proceed"
    return 1
  fi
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

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

#------------------------------------------------------------------------------
# Install GNOME applications.
#------------------------------------------------------------------------------

title "Installing GNOME applications ..."
highlight "You may be prompted for a sudo password (required to use pacman)."

# Install pacman packages.
sudo pacman -Syu
PKGS=()
PKGS+=(gnome-tweaks gnome-software gnome-themes-extra)
PKGS+=(gnome-shell-extensions gnome-shell-extension-appindicator)
PKGS+=(gnome-shell-extension-dash-to-panel)
PKGS+=(libheif gnome-disk-utility gvfs-mtp gvfs-gphoto2)
sudo pacman -S --needed --noconfirm "${PKGS[@]}"

# Install Flatpak packages.
# Add Flathub for the current user, only system-wide is preconfigured.
flatpak remote-add --user --if-not-exists flathub \
  https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak update --noninteractive
PKGS=()
PKGS+=(ca.desrt.dconf-editor org.gnome.eog)
PKGS+=(org.gnome.Calculator org.gnome.Evince org.gnome.Extensions)
PKGS+=(org.gnome.gedit org.gnome.seahorse.Application)
flatpak install --user --noninteractive "${PKGS[@]}"

success "Successfully installed GNOME applications!"

#------------------------------------------------------------------------------
# Configure GNOME Shell.
#------------------------------------------------------------------------------

title "Configuring GNOME Shell ..."

# Activate GNOME extensions. "gnome-extensions enable" fails for extensions
# that the running GNOME Shell has not discovered yet.
gsettings set org.gnome.shell enabled-extensions \
  "['appindicatorsupport@rgcjonas.gmail.com', \
  'dash-to-panel@jderose9.github.com', \
  'user-theme@gnome-shell-extensions.gcampax.github.com']"

# Mask localsearch services, as they may take too much CPU resources.
sudo systemctl mask --global localsearch-3.service &>/dev/null
sudo systemctl mask --global localsearch-control-3.service &>/dev/null
sudo systemctl mask --global localsearch-writeback-3.service &>/dev/null
sudo systemctl mask --global tinysparql-xdg-portal-3.service &>/dev/null

# Disable calls to file indexer.
gsettings set org.freedesktop.Tracker3.Miner.Files enable-monitors false
gsettings set org.freedesktop.Tracker3.Miner.Files index-on-battery false
gsettings set \
  org.freedesktop.Tracker3.Miner.Files index-on-battery-first-time false
gsettings set org.freedesktop.Tracker3.Miner.Files index-optical-discs false
gsettings set org.freedesktop.Tracker3.Miner.Files index-removable-devices false
gsettings set org.freedesktop.Tracker3.Miner.Files index-single-directories "[]"
gsettings set org.freedesktop.Tracker3.Miner.Files index-recursive-directories "[]"
mkdir -p "${HOME}/.config/autostart/"
PATH_LS="/etc/xdg/autostart/localsearch-3.desktop"
if [[ -f "${PATH_LS}" ]]; then
  cp "${PATH_LS}" "${HOME}/.config/autostart/"
  sed -i 's/^X-GNOME-Autostart-enabled=true/X-GNOME-Autostart-enabled=false/' \
    "${HOME}/.config/autostart/localsearch-3.desktop"
fi

# User interface.
gsettings set org.gnome.desktop.calendar show-weekdate true
gsettings set org.gnome.desktop.interface clock-format '24h'
gsettings set org.gnome.desktop.interface clock-show-date true
gsettings set org.gnome.desktop.interface clock-show-seconds true
gsettings set org.gnome.desktop.interface clock-show-weekday true
gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
gsettings set org.gnome.desktop.interface enable-animations false
gsettings set org.gnome.desktop.interface enable-hot-corners false
gsettings set org.gnome.desktop.interface font-antialiasing 'rgba'
gsettings set org.gnome.desktop.interface font-hinting 'none'
gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark'
gsettings set org.gnome.desktop.interface icon-theme 'Numix-Square'
gsettings set org.gnome.desktop.interface monospace-font-name 'Source Code Pro 12'
gsettings set org.gnome.desktop.interface show-battery-percentage true
gsettings set org.gnome.mutter dynamic-workspaces false
gsettings set org.gnome.desktop.wm.preferences num-workspaces 6
gsettings set org.gnome.desktop.wm.preferences button-layout \
  ':minimize,maximize,close'
gsettings set org.gnome.SessionManager logout-prompt false
gsettings set org.gnome.shell favorite-apps \
  "['org.gnome.Nautilus.desktop', 'firefox.desktop', 'org.gnome.Terminal.desktop']"
gsettings set org.gnome.desktop.search-providers disabled \
  "['org.gnome.Nautilus.desktop', 'org.gnome.Calculator.desktop', \
  'firefox.desktop','org.gnome.Terminal.desktop', 'org.gnome.Settings.desktop']"
gsettings set org.gnome.tweaks show-extensions-notice false
# Media handling.
gsettings set org.gnome.desktop.media-handling automount-open false
gsettings set org.gnome.desktop.media-handling autorun-never true
# Keyboard layout.
gsettings set org.gnome.desktop.input-sources sources \
  "[('xkb', 'us+intl'), ('xkb', 'ru')]"
gsettings set org.gnome.desktop.peripherals.keyboard numlock-state true
# Privacy.
gsettings set org.gnome.desktop.privacy send-software-usage-stats false
gsettings set org.gnome.desktop.privacy report-technical-problems false
gsettings set org.gnome.desktop.privacy remove-old-temp-files true
gsettings set org.gnome.desktop.privacy remove-old-trash-files true
gsettings set org.gnome.desktop.privacy remember-recent-files false
gsettings set org.gnome.desktop.privacy remember-app-usage false
gsettings set org.gnome.desktop.privacy old-files-age 30
# USBGuard.
gsettings set org.gnome.desktop.privacy usb-protection true
gsettings set org.gnome.desktop.privacy usb-protection-level 'always'
gsettings set org.gnome.login-screen enable-fingerprint-authentication false
gsettings set org.gnome.login-screen enable-smartcard-authentication false
# Power settings.
gsettings set org.gnome.settings-daemon.plugins.power power-button-action 'suspend'
gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type \
  'nothing'
gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-timeout 900
gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-type \
  'suspend'
gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-timeout \
  900
gsettings set org.gnome.settings-daemon.plugins.power idle-dim true
gsettings set org.gnome.settings-daemon.plugins.power idle-brightness 30
gsettings set org.gnome.settings-daemon.plugins.power ambient-enabled false
# Night light.
gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled true
gsettings set org.gnome.settings-daemon.plugins.color night-light-schedule-automatic \
  false
gsettings set org.gnome.settings-daemon.plugins.color night-light-schedule-from 22
gsettings set org.gnome.settings-daemon.plugins.color night-light-schedule-to 7
gsettings set org.gnome.settings-daemon.plugins.color night-light-temperature 3200
# GNOME File Chooser.
gsettings set org.gtk.Settings.FileChooser show-hidden true
gsettings set org.gtk.Settings.FileChooser sort-directories-first true
gsettings set org.gtk.Settings.FileChooser show-type-column false
gsettings set org.gtk.Settings.FileChooser date-format 'with-time'
gsettings set org.gtk.Settings.FileChooser window-size "(960,960)"
gsettings set org.gtk.gtk4.Settings.FileChooser show-hidden true
gsettings set org.gtk.gtk4.Settings.FileChooser sort-directories-first true
gsettings set org.gtk.gtk4.Settings.FileChooser show-type-column false
gsettings set org.gtk.gtk4.Settings.FileChooser date-format 'with-time'
gsettings set org.gtk.gtk4.Settings.FileChooser window-size "(960,960)"
# Flatpak applications keep their settings inside the sandbox.
# Gedit.
GEDIT=(flatpak run --command=gsettings org.gnome.gedit)
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor \
  style-scheme-for-dark-theme-variant 'oblivion'
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor use-default-font false
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor tabs-size 4
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor syntax-highlighting true
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor display-line-numbers true
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor highlight-current-line false
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor display-right-margin true
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor right-margin-position 80
"${GEDIT[@]}" set org.gnome.gedit.preferences.editor editor-font 'Source Code Pro 14'
"${GEDIT[@]}" set org.gnome.gedit.preferences.ui theme-variant 'dark'
"${GEDIT[@]}" set org.gnome.gedit.plugins.spell highlight-misspelled-words true
"${GEDIT[@]}" set org.gnome.gedit.plugins.spell spell-checking-language 'en_US'
"${GEDIT[@]}" set org.gnome.gedit.plugins active-plugins \
  "['textsize', 'drawspaces', 'quickhighlight', 'docinfo', 'sort', 'spell']"
"${GEDIT[@]}" set org.gnome.gedit.state.file-chooser open-recent true
# Nautilus.
gsettings set org.gnome.nautilus.preferences show-hidden-files true
gsettings set org.gnome.nautilus.preferences open-folder-on-dnd-hover false
gsettings set org.gnome.nautilus.preferences mouse-use-extra-buttons false
gsettings set org.gnome.nautilus.preferences date-time-format 'detailed'
gsettings set org.gnome.nautilus.window-state initial-size "(960,960)"
gsettings set org.gnome.nautilus.icon-view default-zoom-level 'medium'
# Eye of GNOME.
EOG=(flatpak run --command=gsettings org.gnome.eog)
"${EOG[@]}" set org.gnome.eog.ui image-gallery true
"${EOG[@]}" set org.gnome.eog.ui statusbar true
"${EOG[@]}" set org.gnome.eog.ui image-gallery-position 'left'
# Location.
gsettings set org.gnome.system.location enabled false
gsettings set org.gnome.system.location max-accuracy-level 'country'
# GNOME Terminal.
gsettings set org.gnome.Terminal.Legacy.Settings theme-variant 'dark'
gsettings set org.gnome.Terminal.Legacy.Settings confirm-close true
# Set formats.
gsettings set org.gnome.system.locale region 'en_IE.UTF-8'
# Dash to Panel extension.
gsettings set org.gnome.shell.extensions.dash-to-panel appicon-margin 2
gsettings set \
  org.gnome.shell.extensions.dash-to-panel hide-overview-on-startup true

success "Successfully configured GNOME Shell!"

#------------------------------------------------------------------------------
# GNOME icons and desktop shortcuts.
#------------------------------------------------------------------------------

# Install Numix Square icon pack.
yay -S --answerclean All --answerdiff None --removemake \
  numix-icon-theme-git numix-square-icon-theme-git

# Create custom GNOME shortcuts.
PATH_APPS="${HOME}/.local/share/applications"
mkdir -p "${PATH_APPS}"
download "${URL_REPO}/lib/gnome/codium-remote.desktop" \
  "${PATH_APPS}/codium-remote.desktop"
download "${URL_REPO}/lib/gnome/codium-wayland.desktop" \
  "${PATH_APPS}/codium-wayland.desktop"

# Hide useless desktop entries. User entries override the Flatpak ones.
for APP in ebook-viewer lrfviewer ebook-edit; do
  printf '[Desktop Entry]\nType=Application\nName=%s\nNoDisplay=true\n' "${APP}" \
    > "${PATH_APPS}/com.calibre_ebook.calibre.${APP}.desktop"
done

# Create symbolic links for icons.
sudo ln -sfn \
  /usr/share/icons/Numix-Square/48/apps/transmission.svg \
  /usr/share/icons/Numix-Square/48/apps/com.transmissionbt.Transmission.svg

success "Finished configuring GNOME. (some changes may require a reboot)"

#------------------------------------------------------------------------------
