#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script installs the latest Neovim in ~/.local/opt, creates a symlink in
# ~/.local/bin, adds it to PATH and configures Neovim.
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

title "Installing Neovim..."

case "$(uname -m)" in
  x86_64) PKG_NAME="nvim-linux-x86_64" ;;
  aarch64|arm64) PKG_NAME="nvim-linux-arm64" ;;
  *) terminate "Unsupported architecture: $(uname -m)" ;;
esac

# Create directories
PATH_INSTALL="${HOME}/.local/opt"
PATH_BIN="${HOME}/.local/bin"
mkdir -p "${PATH_INSTALL}" "${PATH_BIN}"
PATH_TEMP="$(mktemp -d)"
trap 'rm -rf "${PATH_TEMP}"' EXIT

# Download tarball
URL="https://github.com/neovim/neovim/releases/latest/download"
download "${URL}/${PKG_NAME}.tar.gz" "${PATH_TEMP}/${PKG_NAME}.tar.gz"

# Replace any previous version
rm -rf "${PATH_INSTALL:?}/${PKG_NAME}"
tar -xzf "${PATH_TEMP}/${PKG_NAME}.tar.gz" -C "${PATH_INSTALL}"
ln -sf "${PATH_INSTALL}/${PKG_NAME}/bin/nvim" "${PATH_BIN}/nvim"

# Add nvim to PATH
NVIM_BLOCK='export PATH="${HOME}/.local/bin:${PATH}"'
export PATH="${PATH_BIN}:${PATH}"
append_block "# Add nvim to PATH" "$NVIM_BLOCK" "${HOME}/.zshrc"
append_block "# Add nvim to PATH" "$NVIM_BLOCK" "${HOME}/.bashrc"

# Configure nvim
download "${URL_REPO}/dist/linux/configure-nvim.sh" \
  "${PATH_TEMP}/configure-nvim.sh"
bash "${PATH_TEMP}/configure-nvim.sh"

success "Successfully installed Neovim!"

#------------------------------------------------------------------------------