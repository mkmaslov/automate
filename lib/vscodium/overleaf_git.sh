#!/bin/bash

set -e

# -----------------------------------------------------------------------------
# This script compiles LaTeX source file and synchronizes changes with Overleaf.
# Place in "./.vscode" and run "chmod +x ./.vscode/overleaf_git.sh".
# -----------------------------------------------------------------------------

# Highlight the output.
YELLOW="\e[1;33m" ; RED="\e[1;31m" ; GREEN="\e[1;32m" ; COLOR_OFF="\e[0m"
cprint() { echo -ne "${1}${2}${COLOR_OFF}" ; }
msg() { cprint "${YELLOW}" "${1}\n" ; }
error() { cprint "${RED}" "ERROR: ${1}\n" ; }
success() { cprint "${GREEN}" "${1}\n" ; }

cd "$(dirname "$1")"

# Pull changes from Overleaf.
if [ -d .git ]; then
    git pull 
else
    error 'ERROR: .git folder not found!'
fi

# Compile LaTeX file.
TEX_BASE="$(basename "$1")"
DOC_NOEXT="${TEX_BASE%.*}"
pdflatex -interaction=nonstopmode -halt-on-error "$TEX_BASE"
if [ "$2" = "full" ]; then
    bibtex "$DOC_NOEXT" || true
    pdflatex -interaction=nonstopmode -halt-on-error "$TEX_BASE"
    pdflatex -interaction=nonstopmode -halt-on-error "$TEX_BASE"
fi

# Commit and push changes to Overleaf.
if [ -d .git ]; then
    git add -A
    if git diff --cached --quiet; then
        msg 'WARNING: no changes staged — skipping commit/push.'
    else
        git commit -m "Commit: $(date -u -Iseconds)" && git push || true
    fi
fi
