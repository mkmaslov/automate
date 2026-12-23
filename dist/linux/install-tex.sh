#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install a minimal TeX Live distribution for the current user.
#------------------------------------------------------------------------------


#══════════════════════════════════════════════════════════════════════════════
# VARIABLES
#══════════════════════════════════════════════════════════════════════════════

# Define colors
RED=$'\033[1;31m'
GREEN=$'\033[1;32m'
BLUE=$'\033[1;34m'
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

# Display a title
title() { cprint 1 "$BLUE" "$*\n"; }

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

# Detect the current operating system
detect_os() {
  case "$OSTYPE" in
    darwin*) printf '%s\n' macos ;;
    linux*)  . /etc/os-release; printf '%s\n' "$ID" ;;
  esac
}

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

title "Installing TeX Live..."

# The net installer supports both platforms and selects the matching binaries.
case "$(detect_os)" in
  arch|debian|macos) ;;
  *) terminate "Unsupported OS; supported: Arch Linux, Debian, macOS" ;;
esac

enforce_cmds perl tar

TEXLIVE_ROOT="${HOME}/.texlive"
make_temp_dir TEMP_DIR

# Download and unpack the current TeX Live network installer.
INSTALLER_ARCHIVE="${TEMP_DIR}/install-tl-unx.tar.gz"
download \
  "https://mirror.ctan.org/systems/texlive/tlnet/install-tl-unx.tar.gz" \
  "${INSTALLER_ARCHIVE}"
tar -xzf "${INSTALLER_ARCHIVE}" -C "${TEMP_DIR}"

# The extracted directory contains a date, so discover it without assuming one.
INSTALLER_DIR=""
for PATH_CANDIDATE in "${TEMP_DIR}"/install-tl-*; do
  [[ -d "${PATH_CANDIDATE}" ]] || continue
  [[ -z "${INSTALLER_DIR}" ]] || terminate "Multiple TeX Live installers found"
  INSTALLER_DIR="${PATH_CANDIDATE}"
done
[[ -n "${INSTALLER_DIR}" ]] || terminate "TeX Live installer was not extracted"

# Ask install-tl for its exact host platform identifier, including architecture.
# Current Intel and Apple Silicon Macs both resolve to universal-darwin.
TEXLIVE_PLATFORM="$(perl "${INSTALLER_DIR}/install-tl" -print-platform)"
case "${TEXLIVE_PLATFORM}" in
  ""|*/*) terminate "Invalid TeX Live platform: ${TEXLIVE_PLATFORM}" ;;
esac

# Omitting binary_* lets install-tl select the detected host platform. Keep all
# TeX state under the user's home directory so no root access is required.
INSTALL_PROFILE="${TEMP_DIR}/texlive.profile"
cat > "${INSTALL_PROFILE}" <<EOF
selected_scheme scheme-minimal
TEXDIR ${TEXLIVE_ROOT}
TEXMFCONFIG ${TEXLIVE_ROOT}/texmf-config
TEXMFSYSCONFIG ${TEXLIVE_ROOT}/texmf-config
TEXMFLOCAL ${TEXLIVE_ROOT}/texmf-local
TEXMFHOME ${TEXLIVE_ROOT}/texmf-local
TEXMFVAR ${TEXLIVE_ROOT}/texmf-var
TEXMFSYSVAR ${TEXLIVE_ROOT}/texmf-var
EOF
perl "${INSTALLER_DIR}/install-tl" -profile "${INSTALL_PROFILE}"

TEXLIVE_BIN="${TEXLIVE_ROOT}/bin/${TEXLIVE_PLATFORM}"
TLMGR="${TEXLIVE_BIN}/tlmgr"
[[ -x "${TLMGR}" ]] || terminate "TeX Live manager was not installed: ${TLMGR}"

# Update the installation and add the packages used for scientific papers.
"${TLMGR}" update --self --all
TEX_PACKAGES=(
  revtex physics graphics tools latex-bin geometry amsmath underscore dvipng
  type1cm cm-super url textcase natbib hyperref pdftexcmds infwarerr kvoptions
  etoolbox ulem amscls l3packages xcolor embedfile comment adjustbox epstopdf-pkg
  newtx xpatch xstring carlisle fontaxes oberdiek enumitem makecell fontawesome5
  environ booktabs units microtype newtxtt
)
"${TLMGR}" install "${TEX_PACKAGES[@]}"

# Make the host-specific binaries available in future zsh and bash sessions.
printf -v TEXLIVE_PATH_BLOCK \
  'export PATH="${HOME}/.texlive/bin/%s:${PATH}"' "${TEXLIVE_PLATFORM}"
append_block "# TeX Live binaries" "${TEXLIVE_PATH_BLOCK}" \
  "${HOME}/.zshrc" "${HOME}/.bashrc"

success "Successfully installed TeX Live!"

#------------------------------------------------------------------------------
