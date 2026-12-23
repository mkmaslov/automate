#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install the TexText extension for rendering LaTeX in Inkscape.
# Inkscape is installed by "configure-system.sh".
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
