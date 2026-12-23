#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Build Python from source into ~/.python_local, for systems where packages
# cannot be installed. Then set up a virtual environment at ~/.python_venv
# and install the Python packages.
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

msg "Installing Python from source..."

# Python version and packages to install
PYTHON_VERSION="3.12.8"
PACKAGES=(numpy==1.26.4 matplotlib jupyterlab scipy sympy h5py)

# Verify that build tools are installed
enforce_cmds gcc make tar

# Create directories
PATH_LOCAL="${HOME}/.python_local"
PATH_VENV="${HOME}/.python_venv"
make_temp_dir PATH_TEMP

# Download and unpack the sources
PY_NAME="Python-${PYTHON_VERSION}"
URL_PY="https://www.python.org/ftp/python/${PYTHON_VERSION}"
download "${URL_PY}/${PY_NAME}.tgz" "${PATH_TEMP}/${PY_NAME}.tgz"
tar -xzf "${PATH_TEMP}/${PY_NAME}.tgz" -C "${PATH_TEMP}"

# Replace any previous installation and build (takes some time)
rm -rf "${PATH_LOCAL:?}"
( cd "${PATH_TEMP}/${PY_NAME}" && \
  ./configure --prefix="${PATH_LOCAL}" --quiet && \
  make -j"$(nproc)" && make install )

# Without the headers of these libraries, the modules are silently skipped
"${PATH_LOCAL}/bin/python3" -c 'import ssl, zlib, ctypes' || \
  terminate "Python is built without ssl, zlib or ctypes. Install the" \
    "development files of OpenSSL, zlib and libffi, then run again"

# Set up the virtual environment using the new Python
export PATH="${PATH_LOCAL}/bin:${PATH}"
run_remote linux/install-python.sh

# Install the packages
"${PATH_VENV}/bin/pip" install "${PACKAGES[@]}"

success "Successfully installed Python from source!"

#------------------------------------------------------------------------------
