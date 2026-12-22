#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Install packages used for scientific computing in Julia.
# Julia itself is installed by "configure-system.sh".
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
