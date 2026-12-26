#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script installs Codex and Claude Code for the current user.
# Logging in to the agents is left to the user (it is interactive).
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
