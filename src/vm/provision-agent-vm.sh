#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script runs at the end of the Debian installation (inside the target
# system) and prepares the VM for coding agents:
# - SSH access with a public key for the normal user
# - SSH client configuration
# - shell configuration (zsh, nvim, tmux)
# - first-boot service that installs rootless Docker and the agents
# Usage: <script> USERNAME "SSH_PUBLIC_KEY"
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

export DEBIAN_FRONTEND=noninteractive
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Values passed by preseed.cfg.
VM_USER="${1:?Missing VM username}"
SSH_PUBLIC_KEY="${2:?Missing SSH public key}"

# Disable the installation CD repository before using APT.
sed -i '/^[[:space:]]*deb[[:space:]].*cdrom:/s/^/# /' /etc/apt/sources.list

# Install dependencies for SSH, the shell scripts and the agents (Node.js).
apt-get update
apt-get install -y --no-install-recommends \
  openssh-server ca-certificates curl git zsh vim neovim tmux bat gnupg \
  dbus dbus-user-session nodejs npm

# Install the SSH public key for the normal user.
vm_home="$(get_home "$VM_USER")"
vm_group="$(id -gn "$VM_USER")"

install -d -m 0700 -o "$VM_USER" -g "$vm_group" "$vm_home/.ssh"
printf '%s\n' "$SSH_PUBLIC_KEY" > "$vm_home/.ssh/authorized_keys"
chmod 0600 "$vm_home/.ssh/authorized_keys"
chown "$VM_USER:$vm_group" "$vm_home/.ssh/authorized_keys"
ssh-keygen -l -f "$vm_home/.ssh/authorized_keys" >/dev/null

# SSH client configuration and a directory for private keys.
install -d -m 0700 -o "$VM_USER" -g "$vm_group" "$vm_home/.ssh/keys"
install -m 0600 -o "$VM_USER" -g "$vm_group" /dev/null "$vm_home/.ssh/config"
cat > "$vm_home/.ssh/config" <<'EOF'
# Global settings (for all hosts)
Host *
  # Disable all authentication methods, except public key authentication
  PasswordAuthentication no
  ChallengeResponseAuthentication no
  PubkeyAuthentication yes
  PreferredAuthentications publickey
  # Disable data compression
  Compression no
  # Add keys to a keyring to avoid re-typing SSH key passphrases
  AddKeysToAgent yes
  # Use only local known_hosts file
  UserKnownHostsFile ~/.ssh/known_hosts
  GlobalKnownHostsFile /dev/null
  HashKnownHosts no

# GitHub
Host GitHub
  Hostname github.com
  User git
  IdentityFile ${HOME}/.ssh/keys/GitHub
  HostKeyAlias GitHub
  HostKeyAlgorithms ssh-ed25519
EOF

# Suppress login messages for the normal user.
install -m 0644 -o "$VM_USER" -g "$vm_group" /dev/null "$vm_home/.hushlogin"

# Allow SSH only to the normal user, using public-key authentication.
# Root remains accessible through "su -" with its password.
cat > /etc/ssh/sshd_config.d/00-agent-vm.conf <<EOF
Port 3542
AllowUsers $VM_USER
AuthenticationMethods publickey
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
UsePAM yes
EOF

mkdir -p /run/sshd
/usr/sbin/sshd -t
systemctl enable ssh.service

# Download scripts, they are removed after the first boot.
URL_SCRIPTS="$URL_REPO/dist"
PATH_SETUP="/opt/setup"
install -d -m 0755 "$PATH_SETUP"

for SCRIPT in linux/configure-zsh.sh linux/configure-nvim.sh \
  linux/configure-tmux.sh linux/install-docker.sh vm/install-agents.sh; do
  download "$URL_SCRIPTS/$SCRIPT" "$PATH_SETUP/${SCRIPT##*/}"
done

# Configure both users' shell environments.
for USERNAME in root "$VM_USER"; do
  for SCRIPT in configure-zsh.sh configure-nvim.sh configure-tmux.sh; do
    runuser -u "$USERNAME" -- bash "$PATH_SETUP/$SCRIPT"
  done
  usermod --shell /usr/bin/zsh "$USERNAME"
done

# Systemd is not running yet, so rootless Docker and the agents are installed
# at the first boot. The last command creates a marker for the host script.
cat > /etc/systemd/system/agent-vm-setup.service <<EOF
[Unit]
Description=Install rootless Docker and coding agents for $VM_USER
Wants=network-online.target dbus.service
After=network-online.target dbus.service systemd-user-sessions.service

[Service]
Type=oneshot
Environment=PATH=$PATH
StandardOutput=append:/var/log/agent-vm-setup.log
StandardError=inherit
ExecStart=/bin/bash $PATH_SETUP/install-docker.sh -n $VM_USER
ExecStart=/usr/sbin/runuser -u $VM_USER -- env HOME=$vm_home \
  bash $PATH_SETUP/install-agents.sh
ExecStartPost=/usr/bin/systemctl disable agent-vm-setup.service
ExecStartPost=/usr/bin/rm -rf $PATH_SETUP
ExecStartPost=/usr/bin/touch /var/lib/agent-vm-ready

[Install]
WantedBy=multi-user.target
EOF

systemctl enable agent-vm-setup.service

#------------------------------------------------------------------------------
