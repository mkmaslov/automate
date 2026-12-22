#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script installs and configures ClamAV antivirus.
# Usage: -n USERNAME (the user whose files are excluded from scanning)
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

# Parse CLI arguments.
USAGE="-n USERNAME"
USERNAME=""
while getopts ":n:" OPTION; do
  case "$OPTION" in
    n) USERNAME="$OPTARG" ;;
    *) usage ;;
  esac
done
require_args -n "$USERNAME"
PATH_HOME="$(getent passwd "$USERNAME" | cut -d: -f6)"

title "Installing ClamAV antivirus..."
highlight "You may be prompted for a sudo password. (required to use pacman)"
sudo pacman -S --needed --noconfirm clamav

PATH_TMP="$(mktemp -d)"
trap 'rm -rf "$PATH_TMP"' EXIT

# Replace a pattern in a config file
msed() { sudo sed -i "s,$2,$3,g" "$1"; }

# Edit ClamAV settings
CONF="/etc/clamav/clamd.conf"
for OPTION in ExtendedDetectionInfo "MaxDirectoryRecursion 20" \
  AlertBrokenExecutables AlertEncrypted AlertEncryptedArchive \
  AlertEncryptedDoc AlertOLE2Macros AlertPartitionIntersection \
  OnAccessExcludeUname; do
  msed "$CONF" "^#$OPTION" "$OPTION"
done
msed "$CONF" "^#OnAccessMaxFileSize 10M" "OnAccessMaxFileSize 50M"
msed "$CONF" '^#OnAccessIncludePath /home$' "OnAccessIncludePath /home"

# More hardening, if needed: 
# DetectPUA, AlertBrokenMedia, OnAccessExtraScanning, OnAccessPrevention

# Add folders to ClamAV exclude path
EXCLUDES="OnAccessExcludePath ${PATH_HOME}/.mozilla/firefox/\n"
EXCLUDES+="OnAccessExcludePath ${PATH_HOME}/.cache/mozilla/firefox/\n"
EXCLUDES+="OnAccessExcludePath ${PATH_HOME}/.config/libreoffice/4/user/basic/\n"
EXCLUDES+="OnAccessExcludePath ${PATH_HOME}/.seafile/Seafile/.seafile-data"
awk -v marker='^#?OnAccessExcludePath' -v add="$EXCLUDES" \
  '{print} !i && $0 ~ marker {print add; i=1}' "$CONF" > "${PATH_TMP}/clamd.conf"
# Unlike "mv", "cp" keeps the owner and mode of the config file
sudo cp -- "${PATH_TMP}/clamd.conf" "$CONF"

# Send a desktop notification, when a virus is found
msed "$CONF" "^#VirusEvent /opt/send_virus_alert_sms.sh" \
  "VirusEvent /etc/clamav/virus-event.sh"
echo "clamav ALL = (ALL) NOPASSWD: SETENV: /usr/bin/notify-send" |
  sudo tee /etc/sudoers.d/clamav >/dev/null
download "${URL_REPO}/lib/clamav/virus-event.sh" "${PATH_TMP}/virus-event.sh"
sudo install -m 0755 -o root -g root \
  "${PATH_TMP}/virus-event.sh" /etc/clamav/virus-event.sh

# Pass file descriptors to clamd, so that it can read users' files
PATH_DROPIN="/etc/systemd/system/clamav-clamonacc.service.d"
sudo mkdir -p "$PATH_DROPIN"
sudo tee "${PATH_DROPIN}/override.conf" >/dev/null <<EOF
[Service]
ExecStart=
ExecStart=/usr/sbin/clamonacc -F --fdpass --log=/var/log/clamav/clamonacc.log
EOF

# Enable automatic updates of virus definitions
msed /etc/clamav/freshclam.conf "^#LogTime yes" "LogTime yes"
msed /etc/clamav/freshclam.conf "^#Checks 24" "Checks 24"
sudo touch /var/log/clamav/freshclam.log
sudo chmod 600 /var/log/clamav/freshclam.log
sudo chown clamav /var/log/clamav/freshclam.log
# The running updater locks the log file
sudo systemctl stop clamav-freshclam.service
sudo freshclam

# Enable services
sudo systemctl daemon-reload
sudo systemctl enable --now clamav-freshclam.service \
  clamav-daemon.service clamav-clamonacc.service

success "Successfully installed ClamAV!"

#------------------------------------------------------------------------------
