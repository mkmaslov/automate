#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script installs Codex and Claude Code for the current user.
# Logging in to the agents is left to the user (it is interactive).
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

# Terminate the script unless certain CLI tools are installed
enforce_cmds() {
  local CMD
  for CMD in "$@"; do
    command -v "$CMD" >/dev/null 2>&1 ||
      terminate "Missing required command: $CMD"
  done
}

# Terminate the script unless it runs as root or as a normal user
# Argument: "root" or "normal"
require_user() {
  if [[ "$1" == root ]]; then
    [[ "$EUID" -eq 0 ]] || terminate "Run this script as root"
  else
    [[ "$EUID" -ne 0 ]] || terminate "Run this script as a normal user, not root"
  fi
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

require_user normal
enforce_cmds npm curl

# Agents are installed into ~/.local/bin. Zsh login shells reset PATH in
# /etc/profile, so the block goes to .zprofile and (for non-interactive SSH
# commands, i.e. from agents) to .zshenv.
append_block "# Add ~/.local/bin to PATH" \
  'export PATH="$HOME/.local/bin:$PATH"' \
  "$HOME/.zshenv" "$HOME/.zprofile"
export PATH="$HOME/.local/bin:$PATH"

# Codex
mkdir -p "$HOME/.local" "$HOME/.codex"
npm install --global --prefix "$HOME/.local" @openai/codex
# Preserve existing configuration when redeploying
if [[ ! -e "$HOME/.codex/config.toml" ]]; then
  cat > "$HOME/.codex/config.toml" <<'EOF'
cli_auth_credentials_store = "file"
sandbox_mode = "workspace-write"
approval_policy = "on-request"
[sandbox_workspace_write]
network_access = true
EOF
fi
codex --version

# Claude Code (native installer, no Node.js required)
make_temp_dir PATH_TMP
download "https://claude.ai/install.sh" "$PATH_TMP/install-claude.sh"
bash "$PATH_TMP/install-claude.sh"
claude --version

success "Installed Codex and Claude Code for user: $(id -un)"

#------------------------------------------------------------------------------
