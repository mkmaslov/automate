#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Build Python from source into ~/.python_local, for systems where packages
# cannot be installed. Then set up a virtual environment at ~/.python_venv
# and install the Python packages.
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

URL_REPO="https://raw.githubusercontent.com/mkmaslov/automate/main"

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
COLOR_OFF=$'\033[0m'

#══════════════════════════════════════════════════════════════════════════════
# FUNCTIONS
#══════════════════════════════════════════════════════════════════════════════

# Output text in a given color
cprint() {
  local FD="${1:-1}"
  local COLOR="${2:-}"
  local TEXT="${3:-}"
  # Use colors only if stdout/stderr is a terminal
  if [[ -t "$FD" ]]; then
    printf '%s%b%s' "$COLOR" "$TEXT" "$COLOR_OFF" >&"$FD"
  else
    printf '%b' "$TEXT" >&"$FD"
  fi
}

# Display a message
msg() { cprint 1 "$COLOR_OFF" "$*\n"; }

# Display a success message
success() { cprint 1 "$GREEN" "$*\n"; }

# Display an error message
error() { cprint 2 "$RED" "ERROR: $*\n"; }

# Display an error and terminate the script
terminate() { error "$@"; exit 1; }

# Create a temporary directory, store its path in the variable named "$1" and
# remove the directory on exit. INT and TERM are trapped, so that the EXIT trap
# runs after them. No local variables here, as they could hide the output one.
make_temp_dir() {
  TEMP_DIRS+=("$(mktemp -d "${TMPDIR:-/tmp}/tmp.XXXXXX")")
  printf -v "$1" '%s' "${TEMP_DIRS[${#TEMP_DIRS[@]}-1]}"
  trap 'rm -rf -- "${TEMP_DIRS[@]}"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}

# Download a file using curl or wget, create its directory if needed
# The file is fetched into a temporary one first: AppArmor profiles may confine
# curl to /tmp and parts of $HOME (i.e. no shell rc files, no system paths).
# This also keeps an existing file intact if the download fails.
download() {
  local URL="$1" PATH_OUT="$2" TMP_OUT RC=0
  mkdir -p "$(dirname "$PATH_OUT")"
  command -v wget >/dev/null 2>&1 || enforce_cmds curl
  TMP_OUT="$(mktemp "${TMPDIR:-/tmp}/download.XXXXXX")"
  msg "Downloading ${PATH_OUT}"
  # "cat" keeps the mode and owner of an existing file, unlike "mv"
  {
    if command -v wget >/dev/null 2>&1; then
      wget -q --show-progress "$URL" -O "$TMP_OUT"
    else
      curl -fL --retry 3 --retry-delay 1 --progress-bar "$URL" -o "$TMP_OUT"
    fi && cat "$TMP_OUT" > "$PATH_OUT"
  } || RC=$?
  rm -f "$TMP_OUT"
  return "$RC"
}

# Download a script from "dist/" of the repository and run it
# Arguments: PATH [ARGS...]. Use "RUN_AS=sudo run_remote ..." to run with sudo
run_remote() {
  local SCRIPT="$1" DIR
  shift
  make_temp_dir DIR
  download "${URL_REPO}/dist/${SCRIPT}" "${DIR}/${SCRIPT##*/}"
  ${RUN_AS:-} bash "${DIR}/${SCRIPT##*/}" "$@"
}

# Terminate the script unless certain CLI tools are installed
enforce_cmds() {
  local CMD
  for CMD in "$@"; do
    command -v "$CMD" >/dev/null 2>&1 ||
      terminate "Missing required command: $CMD"
  done
}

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
