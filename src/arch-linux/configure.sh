#!/usr/bin/env bash
set -Eeuo pipefail

# -----------------------------------------------------------------------------
# This script installs and configures applications on Arch Linux.
# It should be run on an already booted fresh Arch Linux installation.
# The installation includes:
# - yay helper for Arch User Repository (AUR)
# - full GNOME configuration
# - useful applications
# --  configures nvim text editor
# --  sets up an isolated python environment with Jupyter Notebook
# --  performs minimal TexLive installation
# --  optionally installs a virtualization stack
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

# -----------------------------------------------------------------------------
# Choose optional software.
# -----------------------------------------------------------------------------

OPTIONS=("Seafile client" "LaTeX and Inkscape" "ClamAV antivirus")
OPTIONS+=("Virtualization (QEMU/KVM, libvirt)")
multi_choice SELECTED OPTIONS "" "Select optional software to install:"

# -----------------------------------------------------------------------------
# Install software
# -----------------------------------------------------------------------------

msg "Installing software ..."
highlight "You may be prompted for a sudo password. (required to use pacman)"
sudo pacman -Syu --noconfirm
PKGS=()
# File system management tools.
PKGS+=(exfatprogs dosfstools)
# Image/video viewing/editing.
PKGS+=(guvcview)
# Check spelling.
PKGS+=(hunspell hunspell-en_us hunspell-de)
# GUI libraries/tools.
PKGS+=(xorg-xeyes qt5-wayland qt6-wayland)
# Text editing.
PKGS+=(cmark-gfm)
sudo pacman -S --needed --noconfirm "${PKGS[@]}"
success "Successfully installed software!"

# -----------------------------------------------------------------------------
# Install "yay" - an Arch User Repository (AUR) helper
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/arch-linux/install-yay.sh" "${TEMP_DIR}/install-yay.sh"
bash "${TEMP_DIR}/install-yay.sh"

# -----------------------------------------------------------------------------
# Install AUR packages.
# -----------------------------------------------------------------------------

msg "Installing software from AUR ..."
yay -S --needed --answerclean All --answerdiff None --removemake \
  vscodium-bin openfortivpn-git ttf-ms-fonts
if [[ "${SELECTED[0]}" == true ]]; then
  yay -S --needed --answerclean None --answerdiff None --removemake \
    seafile-client
fi
success "Successfully installed software from AUR!"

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

download "${URL_REPO}/dist/linux/configure-zsh.sh" "${TEMP_DIR}/configure-zsh.sh"
bash "${TEMP_DIR}/configure-zsh.sh"

# -----------------------------------------------------------------------------
# Configure tmux.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/configure-tmux.sh" "${TEMP_DIR}/configure-tmux.sh"
bash "${TEMP_DIR}/configure-tmux.sh"

# -----------------------------------------------------------------------------
# Configure GNOME.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/arch-linux/configure-gnome.sh" "${TEMP_DIR}/configure-gnome.sh"
bash "${TEMP_DIR}/configure-gnome.sh"

# -----------------------------------------------------------------------------
# Install Python and JupyterLab.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/install-python.sh" "${TEMP_DIR}/install-python.sh"
bash "${TEMP_DIR}/install-python.sh"
download "${URL_REPO}/dist/linux/install-python-scientific.sh" \
  "${TEMP_DIR}/install-python-scientific.sh"
bash "${TEMP_DIR}/install-python-scientific.sh"

# -----------------------------------------------------------------------------
# Install TeX Live and Inkscape.
# -----------------------------------------------------------------------------

if [[ "${SELECTED[1]}" == true ]]; then
  download "${URL_REPO}/dist/linux/install-tex.sh" "${TEMP_DIR}/install-tex.sh"
  bash "${TEMP_DIR}/install-tex.sh"
  # Inkscape requires pdflatex, which is not yet in PATH of this shell
  export PATH="$(echo "${HOME}"/.texlive/bin/*):${PATH}"
  download "${URL_REPO}/dist/arch-linux/install-inkscape.sh" \
    "${TEMP_DIR}/install-inkscape.sh"
  bash "${TEMP_DIR}/install-inkscape.sh"
fi

# -----------------------------------------------------------------------------
# Install Julia.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/install-julia.sh" "${TEMP_DIR}/install-julia.sh"
bash "${TEMP_DIR}/install-julia.sh"

# -----------------------------------------------------------------------------
# Install ClamAV.
# -----------------------------------------------------------------------------

if [[ "${SELECTED[2]}" == true ]]; then
  download "${URL_REPO}/dist/arch-linux/install-clamav.sh" \
    "${TEMP_DIR}/install-clamav.sh"
  bash "${TEMP_DIR}/install-clamav.sh"
fi

# -----------------------------------------------------------------------------
# Configure nvim.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/configure-nvim.sh" "${TEMP_DIR}/configure-nvim.sh"
bash "${TEMP_DIR}/configure-nvim.sh"

# -----------------------------------------------------------------------------
# Install rootless Docker.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/install-docker.sh" "${TEMP_DIR}/install-docker.sh"
sudo bash "${TEMP_DIR}/install-docker.sh" -n "$(id -un)"

# -----------------------------------------------------------------------------
# Install virtualization stack.
# -----------------------------------------------------------------------------

if [[ "${SELECTED[3]}" == true ]]; then
  download "${URL_REPO}/dist/arch-linux/install-virtualization.sh" \
    "${TEMP_DIR}/install-virtualization.sh"
  bash "${TEMP_DIR}/install-virtualization.sh"
fi

# -----------------------------------------------------------------------------
# Configure VS Codium.
# -----------------------------------------------------------------------------

msg "Configuring VS Codium ..."
mkdir -p "${HOME}/.config/VSCodium/User"
# "${HOME}/.var/app/com.vscodium.codium/config/VSCodium/..."
download "${URL_REPO}/lib/vscodium/settings.json" \
  "${HOME}/.config/VSCodium/User/settings.json"
download "${URL_REPO}/lib/vscodium/keybindings.json" \
  "${HOME}/.config/VSCodium/User/keybindings.json"
EXTENSIONS=(james-yu.latex-workshop ms-python.python ms-python.debugpy)
EXTENSIONS+=(ms-toolsai.jupyter ms-toolsai.jupyter-keymap)
EXTENSIONS+=(ms-toolsai.vscode-jupyter-cell-tags ms-toolsai.jupyter-renderers)
EXTENSIONS+=(jeanp413.open-remote-ssh)
EXTENSIONS+=(streetsidesoftware.code-spell-checker)
EXTENSIONS+=(streetsidesoftware.code-spell-checker-german)
for EXTENSION in "${EXTENSIONS[@]}"; do
  codium --install-extension "${EXTENSION}"
done
success "Successfully configured VS Codium!"

# -----------------------------------------------------------------------------
# Miscellaneous tasks.
# -----------------------------------------------------------------------------

msg "Finishing touches ..."

# Enable services.
systemctl enable --user pipewire-pulse

# Enable SSH agent to store passwords during a GNOME session.
systemctl enable --user --now gcr-ssh-agent.socket

# Change lockout settings in PAM
sudo sed -i \
  -e 's/^#\s*deny\s*=.*/deny = 5/' \
  -e 's/^#\s*fail_interval\s*=.*/fail_interval = 600/' \
  -e 's/^#\s*unlock_time\s*=.*/unlock_time = 300/' \
  /etc/security/faillock.conf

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

# -----------------------------------------------------------------------------
