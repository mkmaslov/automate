#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script configures GNOME desktop environment.
# It includes:
# - GNOME applications
# - GNOME Shell configuration
# - appindicators and dash-to-panel GNOME extensions
#------------------------------------------------------------------------------

# BEGIN_SHARED
#------------------------------------------------------------------------------
# This is a placeholder replaced with "shared.sh" when bundling.
# The script fails if the template is run directly.
printf '\e[1;31mERROR: this is a template script, do NOT run this\e[0m\n' >&2
return 1 2>/dev/null || exit 1
#------------------------------------------------------------------------------
# END_SHARED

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
