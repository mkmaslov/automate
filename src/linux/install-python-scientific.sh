#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install scientific packages into an existing virtual environment
# at ~/.python_venv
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

msg "Installing scientific Python packages..."

# Verify that the Python virtual environment exists and is usable
PATH_VENV="${HOME}/.python_venv"
PYTHON="${PATH_VENV}/bin/python"
[ -x "$PYTHON" ] || terminate "Python virtual environment not found at ${PATH_VENV}"
"$PYTHON" -c 'import sys; raise SystemExit(sys.prefix == sys.base_prefix)' || \
  terminate "Python at ${PYTHON} is not running in a virtual environment"

# Install the scientific packages
PACKAGES=(jupyterlab numpy scipy matplotlib sympy pandas h5py pypdf torch)
"$PYTHON" -m pip install "${PACKAGES[@]}"

# Confirm that PyTorch can be imported from the virtual environment
"$PYTHON" -c 'import torch'

# Add Jupyter defaults and alias to .zshrc and .bashrc
JUPYTER_BLOCK='export PYDEVD_DISABLE_FILE_VALIDATION=1
export JUPYTER_CONFIG_DIR="${PYTHON_VENV_PATH}/etc/jupyter"
export JUPYTER_DATA_DIR="${PYTHON_VENV_PATH}/share/jupyter"
export JUPYTER_RUNTIME_DIR="${PYTHON_VENV_PATH}/share/jupyter/runtime"
export IPYTHONDIR="${PYTHON_VENV_PATH}/etc/ipython"'
append_block "# Global Jupyter defaults" "$JUPYTER_BLOCK" \
  "${HOME}/.zshrc" "${HOME}/.bashrc"
JUPYTER_BLOCK='alias venv-jupyter="${PYTHON_VENV_PATH}/bin/jupyter"'
append_block "# Jupyter CLI alias" "$JUPYTER_BLOCK" \
  "${HOME}/.zshrc" "${HOME}/.bashrc"

success "Successfully installed scientific Python packages!"

#------------------------------------------------------------------------------
