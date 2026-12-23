#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install the TexText extension for rendering LaTeX in Inkscape.
# Inkscape is installed by "configure-system.sh".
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

# Terminate the script unless it runs as root or as a normal user
# Argument: "root" or "normal"
require_user() {
  if [[ "$1" == root ]]; then
    [[ "$EUID" -eq 0 ]] || terminate "Run this script as root"
  else
    [[ "$EUID" -ne 0 ]] || terminate "Run this script as a normal user, not root"
  fi
}

#════════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#═════════════════════════════════════════════════════════════════════════════

title "Configuring Inkscape..."

[[ "$(detect_os)" == arch ]] || terminate "This installer requires Arch Linux"
require_user normal
enforce_cmds inkscape jq python3 tar
command -v pdflatex >/dev/null 2>&1 || \
  terminate "Please install LaTeX before proceeding"

make_temp_dir TEMP_DIR

# Resolve and download the latest TexText release.
RELEASE_METADATA="${TEMP_DIR}/release.json"
download \
  "https://api.github.com/repos/textext/textext/releases/latest" \
  "${RELEASE_METADATA}"
VERSION="$(jq -er '.tag_name | select(type == "string" and length > 0)' \
  "${RELEASE_METADATA}")"
ARCHIVE="${TEMP_DIR}/TexText-Linux-${VERSION}.tar.gz"
download \
  "https://github.com/textext/textext/releases/download/${VERSION}/TexText-Linux-${VERSION}.tar.gz" \
  "${ARCHIVE}"
tar -xzf "${ARCHIVE}" -C "${TEMP_DIR}"

# Locate and run the versioned TexText installer directory.
INSTALLER_DIR=""
for PATH_CANDIDATE in "${TEMP_DIR}"/textext-*; do
  [[ -d "${PATH_CANDIDATE}" ]] || continue
  [[ -z "${INSTALLER_DIR}" ]] || terminate "Multiple TexText installers found"
  INSTALLER_DIR="${PATH_CANDIDATE}"
done
[[ -n "${INSTALLER_DIR}" ]] || terminate "TexText installer was not extracted"
( cd "${INSTALLER_DIR}" && python3 setup.py )

# Add the packages used by the repository's LaTeX documents only once.
DEFAULT_PACKAGES_FILE="${HOME}/.config/inkscape/extensions/textext/default_packages.tex"
DEFAULT_PACKAGES='\usepackage{physics,bm,xcolor,amsmath,amssymb}'
[[ -f "${DEFAULT_PACKAGES_FILE}" ]] || \
  terminate "TexText did not create ${DEFAULT_PACKAGES_FILE}"
grep -qxF "${DEFAULT_PACKAGES}" "${DEFAULT_PACKAGES_FILE}" || \
  printf '%s\n' "${DEFAULT_PACKAGES}" >> "${DEFAULT_PACKAGES_FILE}"

success "Successfully configured Inkscape!"

#------------------------------------------------------------------------------
