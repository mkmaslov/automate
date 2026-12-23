#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install packages used for scientific computing in Julia.
# Julia itself is installed by "configure-system.sh".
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

#══════════════════════════════════════════════════════════════════════════════
# MAIN SCRIPT
#══════════════════════════════════════════════════════════════════════════════

msg "Installing Julia packages..."

# Verify that Julia and the Python environment are available
enforce_cmds julia

PATH_VENV="${HOME}/.python_venv"
PYTHON="${PATH_VENV}/bin/python"
JUPYTER="${PATH_VENV}/bin/jupyter"
[ -x "$PYTHON" ] || terminate "Python virtual environment not found at ${PATH_VENV}"
[ -x "$JUPYTER" ] || terminate "Jupyter not found at ${JUPYTER}"

# Install Julia packages and connect IJulia and PyPlot to the Python environment
PYTHON="$PYTHON" JUPYTER="$JUPYTER" \
  julia --startup-file=no --history-file=no <<'JULIA'
  using Pkg

  Pkg.add("IJulia")
  Pkg.add("PyPlot")
  Pkg.add("LinearAlgebra")
  Pkg.add("Printf")
  Pkg.add("ProgressMeter")
  Pkg.add("Unitful")
  Pkg.add("UnitfulAtomic")
  Pkg.add("SparseArrays")
  Pkg.add("WignerSymbols")
  Pkg.add("KrylovKit")
  Pkg.add("Hungarian")
  Pkg.add("HDF5")
  Pkg.build("PyPlot")
JULIA

success "Successfully installed Julia packages!"

#------------------------------------------------------------------------------
