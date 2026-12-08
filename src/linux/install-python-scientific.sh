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

success "Successfully installed scientific Python packages!"

#------------------------------------------------------------------------------
