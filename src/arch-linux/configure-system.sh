#!/usr/bin/env bash
set -Eeuo pipefail

# -----------------------------------------------------------------------------
# This script performs the system-wide part of Arch Linux configuration.
# It requires sudo, and is run by "configure.sh" as the admin user.
# Usage: -n USERNAME [-s] [-l] [-c] [-v] [-d]
# - -n: the normal user, who is configured by "configure.sh"
# - -s: install Seafile client
# - -l: install Inkscape
# - -c: install ClamAV antivirus
# - -v: install virtualization stack
# - -d: install rootless Docker for the normal user
# The configuration includes:
# - system and AUR packages (including the "yay" helper)
# - system-wide settings
# - vim and nvim configuration for the admin and root users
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
USAGE="-n USERNAME [-s] [-l] [-c] [-v] [-d]"
parse_args "n:USERNAME s=SEAFILE l=INKSCAPE c=CLAMAV v=VIRTUALIZATION d=DOCKER" \
  "$@"

# Create and automatically clean up a temporary folder.
make_temp_dir TEMP_DIR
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
# iPhone access.
PKGS+=(gvfs-afc ifuse)
# OpenVPN support in NetworkManager.
PKGS+=(networkmanager-openvpn)
# Command-line tools.
PKGS+=(android-tools hcloud imagemagick mkcert veracrypt)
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

run_remote arch-linux/install-yay.sh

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
# Configure vim and nvim for the admin and root users.
# -----------------------------------------------------------------------------

run_remote linux/configure-nvim.sh
RUN_AS=sudo run_remote linux/configure-nvim.sh

# -----------------------------------------------------------------------------
# Install rootless Docker.
# -----------------------------------------------------------------------------

if [[ "${DOCKER}" == true ]]; then
  RUN_AS=sudo run_remote linux/install-docker.sh -n "${USERNAME}"
fi

# -----------------------------------------------------------------------------
# Install ClamAV.
# -----------------------------------------------------------------------------

if [[ "${CLAMAV}" == true ]]; then
  run_remote arch-linux/install-clamav.sh -n "${USERNAME}"
fi

# -----------------------------------------------------------------------------
# Install virtualization stack.
# -----------------------------------------------------------------------------

if [[ "${VIRTUALIZATION}" == true ]]; then
  run_remote arch-linux/install-virtualization.sh -n "${USERNAME}"
fi

success "Arch Linux system configuration finished!"

# -----------------------------------------------------------------------------
