#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install Inkscape and the TexText extension for rendering LaTeX.
#------------------------------------------------------------------------------

# BEGIN_SHARED
#------------------------------------------------------------------------------
# This is a placeholder replaced with "shared.sh" when bundling.
# The script fails if the template is run directly.
printf '\e[1;31mERROR: this is a template script, do NOT run this\e[0m\n' >&2
return 1 2>/dev/null || exit 1
#------------------------------------------------------------------------------
# END_SHARED

#════════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#═════════════════════════════════════════════════════════════════════════════

title "Installing Inkscape..."

[[ "$(detect_os)" == arch ]] || terminate "This installer requires Arch Linux"
[[ "$(id -u)" -ne 0 ]] || terminate "Run this script as a normal user, not root"
enforce_cmds sudo pacman || exit 1
command -v pdflatex >/dev/null 2>&1 || \
  terminate "Please install LaTeX before proceeding"

highlight "You may be prompted for a sudo password. (required to use pacman)"
sudo pacman -S --needed --noconfirm \
  inkscape gtksourceview3 jq python-tinycss2

enforce_cmds jq python3 tar || exit 1
if ! command -v curl >/dev/null 2>&1 && \
   ! command -v wget >/dev/null 2>&1; then
  terminate 'Install either "curl" or "wget" to proceed'
fi

TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/textext-install.XXXXXX")"
cleanup() {
  local EXIT_CODE=$?
  trap - EXIT
  rm -rf -- "${TEMP_DIR}"
  exit "${EXIT_CODE}"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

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

success "Successfully installed Inkscape!"

#------------------------------------------------------------------------------
