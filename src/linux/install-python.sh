#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install Python into a virtual environment at ~/.python_venv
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

msg "Installing Python..."

# Verify that required packages are installed
enforce_cmds python3
python3 -c 'import ensurepip' 2>/dev/null || \
  terminate "Python venv is required"

# Set up a virtual environment for Python
PATH_VENV="${HOME}/.python_venv"
PIP="${PATH_VENV}/bin/pip"
mkdir -p "${PATH_VENV}/pip-cache" "${PATH_VENV}/pycache"
cat > "${PATH_VENV}/pip.conf" <<EOF
[global]
cache-dir=${PATH_VENV}/pip-cache
require-virtualenv=true
EOF
python3 -m venv "${PATH_VENV}"

# Update pip
"${PIP}" install --upgrade pip --require-virtualenv

# Add shortcuts to .zshrc and .bashrc
VENV_BLOCK='export PYTHON_VENV_PATH="${HOME}/.python_venv"
export PIP_CACHE_DIR="${PYTHON_VENV_PATH}/pip-cache"
export PYTHONPYCACHEPREFIX="${PYTHON_VENV_PATH}/pycache"'
append_block "# Global Python defaults" "$VENV_BLOCK" "${HOME}/.zshrc"
append_block "# Global Python defaults" "$VENV_BLOCK" "${HOME}/.bashrc"
VENV_BLOCK='alias venv-pip="${PYTHON_VENV_PATH}/bin/pip"
alias venv-python="${PYTHON_VENV_PATH}/bin/python"'
append_block "# Python CLI aliases" "$VENV_BLOCK" "${HOME}/.zshrc"
append_block "# Python CLI aliases" "$VENV_BLOCK" "${HOME}/.bashrc"

success "Successfully installed Python!"

#------------------------------------------------------------------------------