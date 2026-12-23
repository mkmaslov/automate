#!/usr/bin/env bash
set -Eeuo pipefail

# -----------------------------------------------------------------------------
# This script configures the environment of the normal user on Arch Linux.
# It should be run by the normal user (no sudo required), in a terminal inside
# the GNOME session, on a fresh installation after "install.sh".
# First, the system-wide part is run as the admin user ("configure-system.sh").
# Then the following is configured for the current user:
# - Flatpak applications
# - zsh and tmux
# - GNOME
# - isolated python environment with Jupyter Notebook
# - minimal TexLive installation and Inkscape
# - Julia packages
# - nvim text editor (the admin and root users are configured by the above)
# - VSCodium
# -----------------------------------------------------------------------------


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

# Display a success message
success() { cprint 1 "$GREEN" "$*\n"; }

# Display an error message
error() { cprint 2 "$RED" "ERROR: $*\n"; }

# Display an error and terminate the script
terminate() { error "$@"; exit 1; }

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

# Terminate the script unless certain CLI tools are installed
enforce_cmds() {
  local CMD
  for CMD in "$@"; do
    command -v "$CMD" >/dev/null 2>&1 ||
      terminate "Missing required command: $CMD"
  done
}

# -----------------------------------------------------------------------------
# Main body of the script
# -----------------------------------------------------------------------------

# Create and automatically clean up a temporary folder.
make_temp_dir TEMP_DIR
cd "${TEMP_DIR}"

# Reach the user session (systemd, D-Bus) even if the terminal lacks the
# variables, i.e. after "su" or over SSH. The user must be logged in.
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-\
unix:path=${XDG_RUNTIME_DIR}/bus}"

# Do not suspend on AC power or blank the screen while the script is running.
gsettings set org.gnome.settings-daemon.plugins.power \
  sleep-inactive-ac-type 'nothing'
gsettings set org.gnome.desktop.session idle-delay 0

# -----------------------------------------------------------------------------
# Choose optional software.
# -----------------------------------------------------------------------------

OPTIONS=("Seafile client" "LaTeX and Inkscape" "ClamAV antivirus")
OPTIONS+=("Virtualization (QEMU/KVM, libvirt)" "Docker (rootless)")
multi_choice SELECTED OPTIONS "" "Select optional software to install:"
SEAFILE="${SELECTED[0]}"
INKSCAPE="${SELECTED[1]}"
CLAMAV="${SELECTED[2]}"
VIRTUALIZATION="${SELECTED[3]}"
DOCKER="${SELECTED[4]}"

# -----------------------------------------------------------------------------
# Run system-wide configuration as the admin user.
# -----------------------------------------------------------------------------

# The admin is the first member of the "wheel" group.
ADMIN="$(getent group wheel | cut -d: -f4 | cut -d, -f1)"
download "${URL_REPO}/dist/arch-linux/configure-system.sh" \
  "${TEMP_DIR}/configure-system.sh"
# Allow the admin to read the script.
chmod 755 "${TEMP_DIR}"
ARGS=(-n "$(id -un)")
[[ "${SEAFILE}" == true ]] && ARGS+=(-s)
[[ "${INKSCAPE}" == true ]] && ARGS+=(-l)
[[ "${CLAMAV}" == true ]] && ARGS+=(-c)
[[ "${VIRTUALIZATION}" == true ]] && ARGS+=(-v)
[[ "${DOCKER}" == true ]] && ARGS+=(-d)
msg "Running system configuration as ${ADMIN} ..."
highlight "Enter the password of ${ADMIN}."
# A pseudo-terminal is required for sudo prompts inside the admin script.
su --pty - "${ADMIN}" -c \
  "$(printf '%q ' bash "${TEMP_DIR}/configure-system.sh" "${ARGS[@]}")"

# -----------------------------------------------------------------------------
# Install Flatpak packages.
# -----------------------------------------------------------------------------

# Add Flathub for the current user, only system-wide is preconfigured.
flatpak remote-add --user --if-not-exists flathub \
  https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak update --noninteractive
PKGS=()
PKGS+=(com.calibre_ebook.calibre us.zoom.Zoom org.videolan.VLC)
PKGS+=(com.github.jeromerobert.pdfarranger com.github.tchx84.Flatseal)
PKGS+=(com.github.xournalpp.xournalpp com.protonvpn.www org.gimp.GIMP)
PKGS+=(com.transmissionbt.Transmission org.libreoffice.LibreOffice)
PKGS+=(org.mozilla.firefox org.signal.Signal org.telegram.desktop)
PKGS+=(com.nextcloud.desktopclient.nextcloud org.keepassxc.KeePassXC)
PKGS+=(org.gnome.EasyTAG org.gnome.Papers org.gnome.Showtime)
PKGS+=(org.cryptomator.Cryptomator)
# GUI frontends of the optional software.
[[ "${CLAMAV}" == true ]] && PKGS+=(io.github.linx_systems.ClamUI)
[[ "${VIRTUALIZATION}" == true ]] && PKGS+=(org.virt_manager.virt-manager)
flatpak install --user --noninteractive "${PKGS[@]}"

# -----------------------------------------------------------------------------
# Configure zsh.
# -----------------------------------------------------------------------------

run_remote linux/configure-zsh.sh

# -----------------------------------------------------------------------------
# Configure tmux.
# -----------------------------------------------------------------------------

run_remote linux/configure-tmux.sh

# -----------------------------------------------------------------------------
# Configure GNOME.
# -----------------------------------------------------------------------------

run_remote arch-linux/configure-gnome.sh

# -----------------------------------------------------------------------------
# Install Python and JupyterLab.
# -----------------------------------------------------------------------------

run_remote linux/install-python.sh
run_remote linux/install-python-scientific.sh

# -----------------------------------------------------------------------------
# Install TeX Live and configure Inkscape.
# -----------------------------------------------------------------------------

if [[ "${INKSCAPE}" == true ]]; then
  run_remote linux/install-tex.sh
  # Inkscape requires pdflatex, which is not yet in PATH of this shell
  TEX_BIN="$(echo "${HOME}"/.texlive/bin/*)"
  export PATH="${TEX_BIN}:${PATH}"
  run_remote arch-linux/configure-inkscape.sh
fi

# -----------------------------------------------------------------------------
# Install Julia packages.
# -----------------------------------------------------------------------------

run_remote linux/configure-julia.sh

# -----------------------------------------------------------------------------
# Configure nvim.
# -----------------------------------------------------------------------------

run_remote linux/configure-nvim.sh

# -----------------------------------------------------------------------------
# Configure VSCodium.
# -----------------------------------------------------------------------------

run_remote arch-linux/configure-codium.sh

# -----------------------------------------------------------------------------
# Miscellaneous tasks.
# -----------------------------------------------------------------------------

msg "Finishing touches ..."

# Enable services.
systemctl enable --user --now pipewire-pulse.socket

# Enable SSH agent to store passwords during a GNOME session.
systemctl enable --user --now gcr-ssh-agent.socket

# Add Seafile to autostart, if installed.
SEAFILE_DESKTOP="/usr/share/applications/com.seafile.seafile-applet.desktop"
if [[ -f "${SEAFILE_DESKTOP}" ]]; then
  mkdir -p "${HOME}/.config/autostart"
  cp "${SEAFILE_DESKTOP}" "${HOME}/.config/autostart/"
fi

# Set Firefox as default browser.
xdg-settings set default-web-browser org.mozilla.firefox.desktop

# Configure git to use keyring.
git config --global credential.helper libsecret

success "Arch Linux configuration finished!"
highlight "Reboot to apply all changes (groups, services, GNOME)."

# -----------------------------------------------------------------------------
