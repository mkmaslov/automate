#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install Python into a virtual environment at ~/.python_venv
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

# Terminate the script unless certain CLI tools are installed
enforce_cmds() {
  local CMD
  for CMD in "$@"; do
    command -v "$CMD" >/dev/null 2>&1 ||
      terminate "Missing required command: $CMD"
  done
}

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
export PYTHONPYCACHEPREFIX="${PYTHON_VENV_PATH}/pycache"
export PYTHON_VENV_BIN="${PYTHON_VENV_PATH}/bin"'
append_block "# Global Python defaults" "$VENV_BLOCK" \
  "${HOME}/.zshrc" "${HOME}/.bashrc"
VENV_BLOCK='alias venv-pip="${PYTHON_VENV_PATH}/bin/pip"
alias venv-python="${PYTHON_VENV_PATH}/bin/python"'
append_block "# Python CLI aliases" "$VENV_BLOCK" \
  "${HOME}/.zshrc" "${HOME}/.bashrc"

success "Successfully installed Python!"

#------------------------------------------------------------------------------
