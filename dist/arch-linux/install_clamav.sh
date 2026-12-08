#!/bin/bash

set -e

# -----------------------------------------------------------------------------
# This script installs and configures ClamAV antivirus.
# -----------------------------------------------------------------------------

# Highlight the output.
YELLOW="\e[1;33m" ; RED="\e[1;31m" ; GREEN="\e[1;32m" ; COLOR_OFF="\e[0m"
cprint() { echo -ne "${1}${2}${COLOR_OFF}\n"; }
msg() { cprint ${YELLOW} "${1}"; }
status() { echo -ne "${YELLOW}${1}${COLOR_OFF}"; }
show_code (){ cprint "\e[1m->  $1\e[0m"; }
error() { cprint ${RED} "${1}\n"; }
success() { cprint ${GREEN} "${1}"; }

# Modified curl.
mcurl () { curl "${1}" -o "${2}" --no-progress-meter ; }

# Modified sed.
msed () { sudo sed -i "s,${2},${3},g" "${1}" ; }

# Create temporary folder.
TEMP_DIR="/tmp/.clamav_install" && mkdir -p ${TEMP_DIR} && cd ${TEMP_DIR}

# Link to GitLab repository.
REPO="https://git.ista.ac.at/mmaslov/scripts/-/raw/main/"

# -----------------------------------------------------------------------------
# Install and configure ClamAV.
# -----------------------------------------------------------------------------

msg "Installing ClamAV antivirus ..."
msg "You may be prompted for a sudo password."
sudo pacman -Sy
sudo pacman -S --needed --noconfirm clamav

# Create default config files.
clamconf -g freshclam.conf > freshclam.conf
clamconf -g clamd.conf > clamd.conf
clamconf -g clamav-milter.conf > clamav-milter.conf

# Edit ClamAV settings.
msed "/etc/clamav/clamd.conf" "#ExtendedDetectionInfo" "ExtendedDetectionInfo"
msed "/etc/clamav/clamd.conf" "#MaxDirectoryRecursion 20" "MaxDirectoryRecursion 20"
msed "/etc/clamav/clamd.conf" "#AlertBrokenExecutables" "AlertBrokenExecutables"
msed "/etc/clamav/clamd.conf" "#AlertEncrypted" "AlertEncrypted"
msed "/etc/clamav/clamd.conf" "#AlertEncryptedArchive" "AlertEncryptedArchive"
msed "/etc/clamav/clamd.conf" "#AlertEncryptedDoc" "AlertEncryptedDoc"
msed "/etc/clamav/clamd.conf" "#AlertOLE2Macros" "AlertOLE2Macros"
msed "/etc/clamav/clamd.conf" "#AlertPartitionIntersection" "AlertPartitionIntersection"
msed "/etc/clamav/clamd.conf" "#OnAccessMaxFileSize 10M" "OnAccessMaxFileSize 50M"
msed "/etc/clamav/clamd.conf" "^#OnAccessIncludePath /home$" "OnAccessIncludePath /home"
msed "/etc/clamav/clamd.conf" "#OnAccessExcludeUname" "OnAccessExcludeUname"

# More hardening:
#msed "/etc/clamav/clamd.conf" "#DetectPUA" "DetectPUA"
#msed "/etc/clamav/clamd.conf" "#AlertBrokenMedia" "AlertBrokenMedia"
#msed "/etc/clamav/clamd.conf" "#OnAccessExtraScanning" "OnAccessExtraScanning"
#msed "/etc/clamav/clamd.conf" "#OnAccessPrevention" "OnAccessPrevention"

# Enable a notification, when a virus is found.
msed "/etc/clamav/clamd.conf" "#VirusEvent /opt/send_virus_alert_sms.sh" \
    "VirusEvent /etc/clamav/virus-event.sh"
MSG_STR="clamav ALL = (ALL) NOPASSWD: SETENV: /usr/bin/notify-send"
echo -e "${MSG_STR}" | sudo tee -a /etc/sudoers.d/clamav > /dev/null
mcurl "${REPO}/resources/clamav/virus-event.sh" "${TEMP_DIR}/virus-event.sh"
sudo mv "${TEMP_DIR}/virus-event.sh" "/etc/clamav/virus-event.sh"
chmod +x "/etc/clamav/virus-event.sh"
msed "/usr/lib/systemd/system/clamav-clamonacc.service" \
    "ExecStart=/usr/sbin/clamonacc -F --log=/var/log/clamav/clamonacc.log --move=/root/quarantine" \
    "ExecStart=/usr/sbin/clamonacc -F --fdpass --log=/var/log/clamav/clamonacc.log"

# Enable automatic updates for virus definitions.
msed "/etc/clamav/freshclam.conf" "#LogTime yes" "LogTime yes"
msed "/etc/clamav/freshclam.conf" "#Checks 24" "Checks 24"
sudo touch /var/log/clamav/freshclam.log
sudo chmod 600 /var/log/clamav/freshclam.log
sudo chown clamav /var/log/clamav/freshclam.log
sudo freshclam

# Enable services.
systemctl enable --now clamav-freshclam.service
systemctl enable --now clamav-daemon.service
systemctl enable --now clamav-clamonacc.service

# Remove directory for temporary files.
rm -rf ${TEMP_DIR}

# -----------------------------------------------------------------------------
