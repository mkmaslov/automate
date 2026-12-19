#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install a minimal TeX Live distribution for the current user.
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

title "Installing TeX Live..."

# The net installer supports both platforms and selects the matching binaries.
case "$(detect_os)" in
  arch|debian|macos) ;;
  *) terminate "Unsupported OS; supported: Arch Linux, Debian, macOS" ;;
esac

enforce_cmds perl tar || exit 1
if ! command -v curl >/dev/null 2>&1 && \
   ! command -v wget >/dev/null 2>&1; then
  terminate 'Install either "curl" or "wget" to proceed'
fi

TEXLIVE_ROOT="${HOME}/.texlive"
TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/texlive-install.XXXXXX")"
cleanup() {
  local EXIT_CODE=$?
  trap - EXIT
  rm -rf -- "${TEMP_DIR}"
  exit "${EXIT_CODE}"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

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
append_block "# TeX Live binaries" "${TEXLIVE_PATH_BLOCK}" "${HOME}/.zshrc"
append_block "# TeX Live binaries" "${TEXLIVE_PATH_BLOCK}" "${HOME}/.bashrc"

success "Successfully installed TeX Live!"

#------------------------------------------------------------------------------
