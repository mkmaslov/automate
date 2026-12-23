#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script provides common functions to be used in .sh scripts.
# Use ./bundle.sh to generate scripts in ../dist/ from templates in ../src/
#------------------------------------------------------------------------------

printf '\e[1;31mERROR: this is a template script, do NOT run this\e[0m\n' >&2
return 1 2>/dev/null || exit 1

# BEGIN_SHARED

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

#------------------------------------------------------------------------------
# User interaction prompts
#------------------------------------------------------------------------------

# Prompt user for a text response
ask() {
  local OUTPUT_VAR="$1" INPUT
  cprint 1 "$BLUE" "${2:-} "
  IFS= read -r INPUT
  printf -v "$OUTPUT_VAR" '%s' "$INPUT"
}

# Prompt user for a hidden text response
ask_secret() {
  local OUTPUT_VAR="$1" INPUT
  cprint 1 "$BLUE" "${2:-} "
  IFS= read -rs INPUT
  printf '\n'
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

# Download a script from "dist/" of the repository and run it
# Arguments: PATH [ARGS...]. Use "RUN_AS=sudo run_remote ..." to run with sudo
run_remote() {
  local SCRIPT="$1" DIR
  shift
  make_temp_dir DIR
  download "${URL_REPO}/dist/${SCRIPT}" "${DIR}/${SCRIPT##*/}"
  ${RUN_AS:-} bash "${DIR}/${SCRIPT##*/}" "$@"
}

# Pull or clone a repository
fetch_git() {
  local REMOTE="$1" DESTINATION="$2"
  enforce_cmds git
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

# Print the home directory of a user
get_home() {
  if command -v getent >/dev/null 2>&1; then
    getent passwd "$1" | cut -d: -f6
  else
    dscl . -read "/Users/$1" NFSHomeDirectory | cut -d' ' -f2-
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

# Retry command until it succeeds (at most 5 attempts)
retry_cmd() {
  local INTERRUPTED=0 ATTEMPT=1
  trap 'INTERRUPTED=1' INT
  until "$@"; do
    local STATUS=$?
    if [ "$INTERRUPTED" -eq 1 ] || [ "$STATUS" -eq 130 ]; then
      trap - INT
      return 130
    fi
    if [ "$ATTEMPT" -ge 5 ]; then
      trap - INT
      return "$STATUS"
    fi
    ATTEMPT=$((ATTEMPT + 1))
    warning "command failed with status ${STATUS}. Retrying..."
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

#------------------------------------------------------------------------------
# Device handling
#------------------------------------------------------------------------------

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
# END_SHARED
#------------------------------------------------------------------------------
