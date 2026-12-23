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
# - nvim text editor
# - VSCodium
# -----------------------------------------------------------------------------

# BEGIN_SHARED
#------------------------------------------------------------------------------
# This is a placeholder replaced with "shared.sh" when bundling.
# The script fails if the template is run directly.
printf '\e[1;31mERROR: this is a template script, do NOT run this\e[0m\n' >&2
return 1 2>/dev/null || exit 1
#------------------------------------------------------------------------------
# END_SHARED

# -----------------------------------------------------------------------------
# Main body of the script
# -----------------------------------------------------------------------------

# Create and automatically clean up a temporary folder.
TEMP_DIR="$(mktemp -d /tmp/.post_install.XXXXXX)"
cleanup() {
  local EXIT_CODE=$?
  rm -rf -- "${TEMP_DIR}"
  return "${EXIT_CODE}"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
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
OPTIONS+=("Virtualization (QEMU/KVM, libvirt)")
multi_choice SELECTED OPTIONS "" "Select optional software to install:"
SEAFILE="${SELECTED[0]}"
INKSCAPE="${SELECTED[1]}"
CLAMAV="${SELECTED[2]}"
VIRTUALIZATION="${SELECTED[3]}"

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
flatpak install --user --noninteractive "${PKGS[@]}"

# -----------------------------------------------------------------------------
# Configure zsh.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/configure-zsh.sh" \
  "${TEMP_DIR}/configure-zsh.sh"
bash "${TEMP_DIR}/configure-zsh.sh"

# -----------------------------------------------------------------------------
# Configure tmux.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/configure-tmux.sh" \
  "${TEMP_DIR}/configure-tmux.sh"
bash "${TEMP_DIR}/configure-tmux.sh"

# -----------------------------------------------------------------------------
# Configure GNOME.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/arch-linux/configure-gnome.sh" \
  "${TEMP_DIR}/configure-gnome.sh"
bash "${TEMP_DIR}/configure-gnome.sh"

# -----------------------------------------------------------------------------
# Install Python and JupyterLab.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/install-python.sh" \
  "${TEMP_DIR}/install-python.sh"
bash "${TEMP_DIR}/install-python.sh"
download "${URL_REPO}/dist/linux/install-python-scientific.sh" \
  "${TEMP_DIR}/install-python-scientific.sh"
bash "${TEMP_DIR}/install-python-scientific.sh"

# -----------------------------------------------------------------------------
# Install TeX Live and configure Inkscape.
# -----------------------------------------------------------------------------

if [[ "${INKSCAPE}" == true ]]; then
  download "${URL_REPO}/dist/linux/install-tex.sh" "${TEMP_DIR}/install-tex.sh"
  bash "${TEMP_DIR}/install-tex.sh"
  # Inkscape requires pdflatex, which is not yet in PATH of this shell
  TEX_BIN="$(echo "${HOME}"/.texlive/bin/*)"
  export PATH="${TEX_BIN}:${PATH}"
  download "${URL_REPO}/dist/arch-linux/configure-inkscape.sh" \
    "${TEMP_DIR}/configure-inkscape.sh"
  bash "${TEMP_DIR}/configure-inkscape.sh"
fi

# -----------------------------------------------------------------------------
# Install Julia packages.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/configure-julia.sh" \
  "${TEMP_DIR}/configure-julia.sh"
bash "${TEMP_DIR}/configure-julia.sh"

# -----------------------------------------------------------------------------
# Configure nvim.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/configure-nvim.sh" \
  "${TEMP_DIR}/configure-nvim.sh"
bash "${TEMP_DIR}/configure-nvim.sh"

# -----------------------------------------------------------------------------
# Configure VSCodium.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/arch-linux/configure-codium.sh" \
  "${TEMP_DIR}/configure-codium.sh"
bash "${TEMP_DIR}/configure-codium.sh"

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
