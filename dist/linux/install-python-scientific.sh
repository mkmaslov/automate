#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install scientific packages into an existing virtual environment
# at ~/.python_venv
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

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

# Check whether a file ends with a newline
file_ends_with_newline() {
  [[ ! -s "$1" ]] && return 0
  [[ "$(tail -c 1 "$1" | od -An -t x1 | tr -d ' ')" == "0a" ]]
}

# Append block of text to files, or replace the block if it is already there
# Block starts with a comment, ends with a horizontal line
# Arguments: COMMENT BLOCK FILE...
append_block() {
  local COMMENT="$1" BLOCK="$2" FILE
  local LINE FOOTER FULL_BLOCK TMP="" BLOCK_TMP
  shift 2
  printf -v LINE '%*s' 79 ''
  FOOTER="#${LINE// /-}"
  FULL_BLOCK="$(printf '%s\n%s\n%s\n' "$COMMENT" "$BLOCK" "$FOOTER")"
  BLOCK_TMP="$(mktemp "${TMPDIR:-/tmp}/block.XXXXXX")"
  trap 'rm -f "$TMP" "$BLOCK_TMP"' RETURN
  printf '%s' "$FULL_BLOCK" > "$BLOCK_TMP"
  for FILE in "$@"; do
    touch "$FILE"
    if grep -qxF "$COMMENT" "$FILE"; then
      TMP="$(mktemp "${FILE}.tmp.XXXXXX")"
      # To avoid awk failures, awk should read from a file
      awk -v start="$COMMENT" -v end="$FOOTER" -v block_file="$BLOCK_TMP" '
        $0 == start {
          while ((getline line < block_file) > 0) {
            print line
          }
          close(block_file)
          in_block = 1
          next
        }
        in_block && $0 == end {
          in_block = 0
          next
        }
        !in_block {
          print
        }
      ' "$FILE" > "$TMP" || return 1
      mv "$TMP" "$FILE"; TMP=""
      success "Updated block in $FILE: $COMMENT"
    else
      file_ends_with_newline "$FILE" || printf '\n' >> "$FILE"
      printf '%s\n' "$FULL_BLOCK" >> "$FILE"
      success "Added block to $FILE: $COMMENT"
    fi
  done
}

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
