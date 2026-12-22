#!/usr/bin/env bash
set -Eeuo pipefail

# -----------------------------------------------------------------------------
# This script performs the system-wide part of Arch Linux configuration.
# It requires sudo, and is run by "configure.sh" as the admin user.
# Usage: -n USERNAME [-s] [-l] [-c] [-v]
# - -n: the normal user, who is configured by "configure.sh"
# - -s: install Seafile client
# - -l: install Inkscape
# - -c: install ClamAV antivirus
# - -v: install virtualization stack
# The configuration includes:
# - system and AUR packages (including the "yay" helper)
# - system-wide settings
# - rootless Docker for the normal user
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

# Parse CLI arguments.
USAGE="-n USERNAME [-s] [-l] [-c] [-v]"
USERNAME=""
SEAFILE=false
INKSCAPE=false
CLAMAV=false
VIRTUALIZATION=false
while getopts ":n:slcv" OPTION; do
  case "$OPTION" in
    n) USERNAME="$OPTARG" ;;
    s) SEAFILE=true ;;
    l) INKSCAPE=true ;;
    c) CLAMAV=true ;;
    v) VIRTUALIZATION=true ;;
    *) usage ;;
  esac
done
require_args -n "$USERNAME"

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
# Install software.
# -----------------------------------------------------------------------------

title "Installing software ..."
highlight "You may be prompted for a sudo password. (required to use pacman)"
sudo pacman -Syu --noconfirm
PKGS=()
# File system management tools.
PKGS+=(exfatprogs dosfstools)
# Webcam viewing.
PKGS+=(guvcview)
# Check spelling.
PKGS+=(hunspell hunspell-en_us hunspell-de)
# GUI libraries/tools.
PKGS+=(xorg-xeyes qt5-wayland qt6-wayland)
# Markdown rendering.
PKGS+=(cmark-gfm)
# GNOME applications and extensions.
PKGS+=(gnome-tweaks gnome-software gnome-themes-extra)
PKGS+=(gnome-shell-extensions gnome-shell-extension-appindicator)
PKGS+=(gnome-shell-extension-dash-to-panel)
PKGS+=(libheif gnome-disk-utility gvfs-mtp gvfs-gphoto2)
# Host prompt of the VSCodium remote shortcut.
PKGS+=(zenity)
# Inkscape and dependencies of its TexText extension.
if [[ "${INKSCAPE}" == true ]]; then
  PKGS+=(inkscape gtksourceview3 jq python-tinycss2)
fi
sudo pacman -S --needed --noconfirm "${PKGS[@]}"
success "Successfully installed software!"

# -----------------------------------------------------------------------------
# Install "yay" - an Arch User Repository (AUR) helper
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/arch-linux/install-yay.sh" \
  "${TEMP_DIR}/install-yay.sh"
bash "${TEMP_DIR}/install-yay.sh"

# -----------------------------------------------------------------------------
# Install AUR packages.
# -----------------------------------------------------------------------------

title "Installing software from AUR ..."
AUR=(vscodium-bin julia-bin openfortivpn-git ttf-ms-fonts)
# Icon theme for GNOME.
AUR+=(numix-icon-theme-git numix-square-icon-theme-git)
if [[ "${SEAFILE}" == true ]]; then
  AUR+=(seafile-client)
fi
yay -S --noconfirm --needed --answerclean All --answerdiff None \
  --removemake "${AUR[@]}"
success "Successfully installed software from AUR!"

# -----------------------------------------------------------------------------
# Apply system-wide settings.
# -----------------------------------------------------------------------------

title "Configuring system ..."

# Mask localsearch services, as they may take too much CPU resources.
sudo systemctl mask --global localsearch-3.service &>/dev/null
sudo systemctl mask --global localsearch-control-3.service &>/dev/null
sudo systemctl mask --global localsearch-writeback-3.service &>/dev/null
sudo systemctl mask --global tinysparql-xdg-portal-3.service &>/dev/null

# Create symbolic links for icons.
sudo ln -sfn \
  /usr/share/icons/Numix-Square/48/apps/transmission.svg \
  /usr/share/icons/Numix-Square/48/apps/com.transmissionbt.Transmission.svg

# Change lockout settings in PAM.
sudo sed -i \
  -e 's/^#\s*deny\s*=.*/deny = 5/' \
  -e 's/^#\s*fail_interval\s*=.*/fail_interval = 600/' \
  -e 's/^#\s*unlock_time\s*=.*/unlock_time = 300/' \
  /etc/security/faillock.conf
success "Successfully configured system!"

# -----------------------------------------------------------------------------
# Install rootless Docker.
# -----------------------------------------------------------------------------

download "${URL_REPO}/dist/linux/install-docker.sh" \
  "${TEMP_DIR}/install-docker.sh"
sudo bash "${TEMP_DIR}/install-docker.sh" -n "${USERNAME}"

# -----------------------------------------------------------------------------
# Install ClamAV.
# -----------------------------------------------------------------------------

if [[ "${CLAMAV}" == true ]]; then
  download "${URL_REPO}/dist/arch-linux/install-clamav.sh" \
    "${TEMP_DIR}/install-clamav.sh"
  bash "${TEMP_DIR}/install-clamav.sh" -n "${USERNAME}"
fi

# -----------------------------------------------------------------------------
# Install virtualization stack.
# -----------------------------------------------------------------------------

if [[ "${VIRTUALIZATION}" == true ]]; then
  download "${URL_REPO}/dist/arch-linux/install-virtualization.sh" \
    "${TEMP_DIR}/install-virtualization.sh"
  bash "${TEMP_DIR}/install-virtualization.sh" -n "${USERNAME}"
fi

success "Arch Linux system configuration finished!"

# -----------------------------------------------------------------------------
