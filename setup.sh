#!/usr/bin/env bash

# Exit on error, undefined variables, and pipe failures
set -euo pipefail

# Enforce working directory to the script's location
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

# Color definitions
RED='\033[0;31m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# Log functions
banner() {
  echo
  echo -e "${BLUE}${BOLD}╔══════════════════════════════════════════════════════════════════╗${NC}"
  printf "${BLUE}${BOLD}║${NC} ${CYAN}${BOLD}%-64s ${BLUE}${BOLD}║${NC}\n" "$1"
  echo -e "${BLUE}${BOLD}╚══════════════════════════════════════════════════════════════════╝${NC}"
  echo
}
info() { echo -e "${CYAN}  ℹ${NC} $1"; }
warning() { echo -e "${YELLOW}  ⚠${NC} $1"; }
error() { echo -e "${RED}  ✗${NC} $1" >&2; }
skip() { info "Skipping: $1 (disabled via flag)"; }

# Error handler with enhanced output
trap 'error "Script failed at line $LINENO in $BASH_SOURCE"; exit 1' ERR

OS_NAME=$(uname -s 2>/dev/null || printf unknown)
IS_DARWIN=false
IS_DEBIAN=false
[[ "$OS_NAME" == "Darwin" ]] && IS_DARWIN=true
command -v apt-get &>/dev/null && IS_DEBIAN=true

SEMBLE_VERSION="0.5.4"
SEMBLE_UVX_PACKAGE="semble[mcp]==${SEMBLE_VERSION}"

# Section flags (all enabled by default)
DO_SSH=true
DO_APT=true
DO_HOMEBREW=true
DO_BREWFILE=true
DO_SYMLINKS=true
DO_OLLAMA=true
DO_NEOVIM=true
DO_ZSH=true
DO_MACOS=true
DO_MISE=true

usage() {
  cat <<'USAGE'
Usage: setup.sh [OPTIONS]

Options:
  --no-ssh        Skip SSH key generation and GitHub authorization
  --no-apt        Skip Debian/Ubuntu system package installation
  --no-homebrew   Skip Homebrew installation
  --no-brewfile   Skip macOS software installation (Brewfile)
  --no-symlinks   Skip symlinking dotfiles
  --no-ollama     Skip Ollama service startup and model installation
  --no-neovim     Skip Neovim plugin sync
  --no-zsh        Skip ZSH plugin installation
  --no-macos      Skip macOS defaults configuration
  --no-mise       Skip mise tool installation
  -h, --help      Show this help message
USAGE
}

for arg in "$@"; do
  case "$arg" in
    --no-ssh) DO_SSH=false ;;
    --no-apt) DO_APT=false ;;
    --no-homebrew) DO_HOMEBREW=false ;;
    --no-brewfile) DO_BREWFILE=false ;;
    --no-symlinks) DO_SYMLINKS=false ;;
    --no-ollama) DO_OLLAMA=false ;;
    --no-neovim) DO_NEOVIM=false ;;
    --no-zsh) DO_ZSH=false ;;
    --no-macos) DO_MACOS=false ;;
    --no-mise) DO_MISE=false ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      error "Unknown option: $arg"
      usage >&2
      exit 1
      ;;
  esac
done

# Sections that only make sense on macOS auto-disable elsewhere. The Brewfile is
# intentionally macOS-only and must never run on Linux. Headless Linux hosts
# also stay read-only against GitHub rather than minting a write SSH key.
if ! $IS_DARWIN; then
  DO_SSH=false
  DO_HOMEBREW=false
  DO_BREWFILE=false
  DO_MACOS=false
fi

if $IS_DARWIN || ! $IS_DEBIAN; then
  DO_APT=false
fi

if [[ -d "$HOME/.local/share/mise/shims" && ":$PATH:" != *":$HOME/.local/share/mise/shims:"* ]]; then
  export PATH="$HOME/.local/share/mise/shims:$PATH"
fi

ensure_sudo() {
  if ! sudo -n true 2>/dev/null; then
    warning "Some steps require administrator privileges (sudo). You may be prompted for your password."
  fi
  sudo -v
}

current_login_shell() {
  local user="$1"
  if $IS_DARWIN && command -v dscl &>/dev/null; then
    dscl . -read "/Users/$user" UserShell 2>/dev/null | awk '{print $2}' || true
  elif command -v getent &>/dev/null; then
    getent passwd "$user" 2>/dev/null | awk -F: '{print $7}' || true
  elif [[ -r /etc/passwd ]]; then
    awk -F: -v user="$user" '$1 == user {print $7; exit}' /etc/passwd || true
  else
    printf '%s\n' "${SHELL:-}"
  fi
}

preferred_zsh_path() {
  if $IS_DARWIN && [[ -x /bin/zsh ]]; then
    printf '%s\n' /bin/zsh
    return 0
  fi

  command -v zsh 2>/dev/null
}

ensure_shell_allowed() {
  local shell_path="$1"
  [[ -r /etc/shells ]] || return 0
  grep -Fxq "$shell_path" /etc/shells && return 0

  info "Adding zsh to /etc/shells: $shell_path"
  if [[ -w /etc/shells ]]; then
    if ! printf '%s\n' "$shell_path" >>/etc/shells; then
      warning "Failed to update /etc/shells; skipping default shell change"
      return 1
    fi
  elif command -v sudo &>/dev/null; then
    if ! printf '%s\n' "$shell_path" | sudo tee -a /etc/shells >/dev/null; then
      warning "Failed to update /etc/shells with sudo; skipping default shell change"
      return 1
    fi
  else
    warning "Cannot update /etc/shells without sudo; skipping default shell change"
    return 1
  fi
}

set_default_zsh_shell() {
  local user="${USER:-}"
  if [[ -z "$user" ]]; then
    warning "USER is not set; skipping default shell change"
    return 0
  fi

  local zsh_path
  zsh_path=$(preferred_zsh_path)
  if [[ -z "$zsh_path" ]]; then
    warning "zsh not found, skipping default shell change"
    return 0
  fi

  local current_shell
  current_shell=$(current_login_shell "$user")
  if [[ "${current_shell##*/}" == "zsh" ]]; then
    info "Default shell already set to zsh for $user: $current_shell"
    return 0
  fi

  if [[ "$current_shell" == "$zsh_path" ]]; then
    info "Default shell already set to zsh for $user: $zsh_path"
    return 0
  fi

  ensure_shell_allowed "$zsh_path" || return 0

  info "Setting default shell for $user to $zsh_path"
  if chsh -s "$zsh_path" "$user"; then
    info "Default shell updated; it will apply to the next login session"
  elif command -v sudo &>/dev/null && sudo chsh -s "$zsh_path" "$user"; then
    info "Default shell updated; it will apply to the next login session"
  else
    warning "Failed to change default shell to $zsh_path"
  fi
}

# Start script
banner "DOTFILES SETUP SCRIPT"
info "Starting dotfiles installation and system configuration..."
info "Working directory: $(pwd)"
info "Date: $(date '+%Y-%m-%d %H:%M:%S')"

banner "SETUP SSH"
if $DO_SSH; then

  # Ensure an SSH key exists for GitHub authentication
  SSH_KEY="$HOME/.ssh/id_ed25519"
  if [[ ! -f "$SSH_KEY" ]]; then
    info "No SSH key found at $SSH_KEY"
    info "Generating a new Ed25519 SSH key..."
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    ssh-keygen -t ed25519 -f "$SSH_KEY" -C "$(whoami)@$(hostname)"
    info "SSH key generated successfully"
  else
    info "SSH key found at $SSH_KEY"
  fi

  # Check if the SSH key is already authorized on GitHub
  # Note: ssh -T always exits 1 (no shell access), so avoid pipefail by capturing output first
  SSH_TEST=$(ssh -T git@github.com 2>&1 || true)
  if echo "$SSH_TEST" | grep -q "successfully authenticated"; then
    info "SSH key is already authorized on GitHub"
  else
    echo
    info "Your public SSH key:"
    echo
    echo -e "  ${BOLD}$(cat "$SSH_KEY.pub")${NC}"
    echo
    info "Add it here: ${BOLD}https://github.com/settings/keys${NC}"
    echo
    warning "Press Enter once the key is added to GitHub..."
    read -r
  fi

  # Switch the dotfiles remote from HTTPS (read-only clone) to SSH (read-write)
  CURRENT_REMOTE=$(git remote get-url origin 2>/dev/null || true)
  SSH_REMOTE="git@github.com:aymericbeaumet/dotfiles.git"
  if [[ "$CURRENT_REMOTE" != "$SSH_REMOTE" ]]; then
    info "Switching git remote from HTTPS to SSH..."
    git remote set-url origin "$SSH_REMOTE"
    info "Remote origin updated to $SSH_REMOTE"
  else
    info "Git remote already set to SSH: $SSH_REMOTE"
  fi

else
  skip "SSH Key & Git Remote"
fi

banner "SETUP APT"
if $DO_APT; then

  if command -v apt-get &>/dev/null; then
    ensure_sudo

    APT_PACKAGES=(
      bash
      build-essential
      ca-certificates
      curl
      git
      libpq-dev
      libreadline-dev
      libssl-dev
      lm-sensors
      pkg-config
      postgresql-client
      python3
      python3-pip
      python3-venv
      w3m
      wireguard-tools
      xdg-utils
      uuid-dev
      zlib1g-dev
      zsh
    )

    info "Installing Debian/Ubuntu bootstrap and system packages..."
    sudo apt-get update
    sudo apt-get install -y "${APT_PACKAGES[@]}"
    # Leave OS upgrades and package pruning to host management / unattended-upgrades.
  else
    warning "apt-get not found, skipping Debian/Ubuntu packages"
  fi

else
  skip "Debian/Ubuntu System Packages"
fi

banner "SETUP HOMEBREW"
if $DO_HOMEBREW; then

  if ! $IS_DARWIN; then
    warning "Homebrew bootstrap is macOS-only in this dotfiles setup"
  elif ! command -v brew &>/dev/null; then
    warning "Homebrew not found. Installing Homebrew..."
    warning "About to download and run the official Homebrew install script (https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)."
    warning "No checksum verification is performed; ensure you trust the source. Press Enter to continue or Ctrl+C to abort."
    read -r
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    eval "$(/opt/homebrew/bin/brew shellenv)"
  else
    info "Homebrew is already installed at $(command -v brew)"
    info "Homebrew version: $(brew --version | head -n1)"
  fi

  # Keep the bootstrappers current, not merely present: `brew bundle` runs with
  # --no-upgrade, and an old mise rejects backends that project configs use.
  if $IS_DARWIN && command -v brew &>/dev/null; then
    for package in mise zsh; do
      if ! brew list --formula "$package" &>/dev/null; then
        info "Installing Homebrew bootstrap package: $package"
        brew install "$package"
      elif [[ -n $(brew outdated --formula --quiet "$package" 2>/dev/null) ]]; then
        info "Upgrading Homebrew bootstrap package: $package"
        brew upgrade --formula "$package"
      else
        info "Homebrew bootstrap package already current: $package"
      fi
    done
  fi

else
  skip "Homebrew Installation"
fi

banner "SETUP MACOS SOFTWARE"
if $DO_BREWFILE; then

  if ! $IS_DARWIN; then
    warning "Brewfile is macOS-only; refusing to run it on $OS_NAME"
  elif ! command -v brew &>/dev/null; then
    warning "Homebrew not found, skipping Brewfile"
  elif [[ -f ./Brewfile ]]; then
    info "Installing macOS software from Brewfile..."
    # Trust every installed tap so Bundle can inspect stale packages while it
    # builds the cleanup plan. Brewfile taps also declare `trusted: true`, which
    # keeps their trust after forced cleanup resets Homebrew's global trust store.
    while IFS= read -r tap_name; do
      [[ -n "$tap_name" ]] || continue
      info "Trusting Homebrew tap: $tap_name"
      brew trust --tap "$tap_name"
    done < <({
      brew tap
      awk -F"'" '
        /^tap / { print $2; next }
        /^(brew|cask) / { if (split($2, p, "/") >= 3) print p[1] "/" p[2] }
      ' ./Brewfile
    } | sort -u)
    brew bundle install --no-upgrade --file ./Brewfile
    info "Pruning Homebrew packages not listed in Brewfile..."
    # Homebrew Bundle does not forward --force to its nested `brew untap`, so
    # clean packages without tap removal, then force-untap stale taps explicitly
    # so neither step prompts. Forced cleanup resets trust to the Brewfile's, and
    # Homebrew uninstalls kegs and installed casks of untrusted taps without it.
    brew bundle cleanup --force --no-tap --file ./Brewfile

    brewfile_taps=$(brew bundle list --tap --file ./Brewfile)
    while IFS= read -r tap_name; do
      [[ -n "$tap_name" ]] || continue
      [[ "$tap_name" != homebrew/* ]] || continue
      grep -Fxq "$tap_name" <<<"$brewfile_taps" && continue

      info "Untapping Homebrew tap not listed in Brewfile: $tap_name"
      brew untap --force "$tap_name"
    done < <(brew tap)
  else
    warning "Brewfile not found, skipping Homebrew dependencies"
  fi

else
  skip "macOS Software"
fi

banner "SETUP MISE"
if $DO_MISE; then

  if ! command -v mise &>/dev/null; then
    if $IS_DARWIN && command -v brew &>/dev/null; then
      info "Installing mise with Homebrew bootstrap..."
      brew install mise
    elif $IS_DEBIAN && command -v apt-get &>/dev/null && command -v gpg &>/dev/null; then
      ensure_sudo
      info "Installing mise from the signed official APT repository..."
      sudo install -dm 755 /etc/apt/keyrings
      curl -fsSL https://mise.jdx.dev/gpg-key.pub | gpg --dearmor | sudo tee /etc/apt/keyrings/mise-archive-keyring.gpg >/dev/null
      echo "deb [signed-by=/etc/apt/keyrings/mise-archive-keyring.gpg arch=$(dpkg --print-architecture)] https://mise.jdx.dev/deb stable main" |
        sudo tee /etc/apt/sources.list.d/mise.list >/dev/null
      sudo apt-get update
      sudo apt-get install -y mise
    elif command -v curl &>/dev/null; then
      warning "mise not found. About to download and run the official mise installer (https://mise.run)."
      warning "No checksum verification is performed; ensure you trust the source. Press Enter to continue or Ctrl+C to abort."
      read -r
      curl -fsSL https://mise.run | sh
      export PATH="$HOME/.local/bin:$PATH"
    else
      warning "mise and curl not found, skipping tool installation"
    fi
  fi

  if command -v mise &>/dev/null; then
    mise_source_config="$PWD/.config/mise/config.toml"
    if [[ ! -f "$mise_source_config" ]]; then
      warning "mise config not found at $mise_source_config"
    fi

    # Auto-answer "yes" to mise prompts (e.g. the config-trust prompt that fires
    # the first time mise sees this repo on a new host) so setup.sh stays
    # non-interactive.
    export MISE_YES=1
    if [[ -f "$mise_source_config" ]]; then
      mise trust "$mise_source_config" >/dev/null 2>&1 || true
    fi

    # Never forward the keyring's full-scope `gh auth token` to third-party tool
    # installers; honor only an explicitly provided read-only MISE_GITHUB_TOKEN.
    mise_github_token="${MISE_GITHUB_TOKEN:-}"
    if [[ -n "$mise_github_token" ]]; then
      info "Using explicit MISE_GITHUB_TOKEN for mise release downloads"
    fi

    mise_with_github_token() {
      if [[ -n "$mise_github_token" ]]; then
        env -u GH_TOKEN -u GITHUB_TOKEN GITHUB_TOKEN="$mise_github_token" mise "$@"
      else
        mise "$@"
      fi
    }

    # mise holds back releases younger than minimum_release_age (24h by
    # default) and warns about each one. That quarantine is intentional, so its
    # notices become one summary line; every other message passes through.
    mise_with_release_age_summary() {
      local held status
      held=$(mktemp)
      mise_with_github_token "$@" 2>&1 | awk -v held="$held" '
        /ignored by minimum_release_age/ && match($0, /newer [^ ]+ release [^ ]+/) {
          split(substr($0, RSTART, RLENGTH), field, " ")
          print field[2] " " field[4] >>held
          next
        }
        { print; fflush() }'
      status=${PIPESTATUS[0]}
      if [[ -s "$held" ]]; then
        info "Held back until a day old: $(paste -sd, "$held" | sed 's/,/, /g')"
      fi
      rm -f "$held"
      return "$status"
    }

    # Homebrew keeps the macOS mise current; the mise.run install on Linux
    # updates itself. Package-managed installs refuse self-update.
    if [[ "$(command -v mise)" == "$HOME/.local/bin/mise" ]]; then
      info "Updating mise..."
      if ! mise_with_github_token self-update --yes; then
        warning "mise self-update failed; continuing with $(mise --version)"
      fi
    fi

    install_mise_bootstrap_tool() {
      local tool="$1"
      if ! grep -Eq "^[[:space:]]*${tool}[[:space:]]*=" "$mise_source_config" 2>/dev/null; then
        return 0
      fi

      info "Installing mise bootstrap tool: $tool..."
      mise_with_github_token install "$tool"
      export PATH="$HOME/.local/share/mise/shims:$PATH"
      mise reshim "$tool" >/dev/null 2>&1 || true
      hash -r 2>/dev/null || true
    }

    # The Semble backend uses uv instead of a separate pipx installation.
    install_mise_bootstrap_tool uv

    info "Installing mise tools from global config..."
    if ! mise_with_release_age_summary install; then
      warning "Some mise tools failed to install; continuing with available tools"
    fi
    export PATH="$HOME/.local/share/mise/shims:$PATH"

    # Upgrade every tool, not just the agent clients: `mise install` only adds
    # missing tools, so pins like "latest" otherwise keep their first install.
    info "Upgrading all mise tools to their configured latest versions..."
    if ! mise_with_release_age_summary upgrade; then
      warning "Some mise tools failed to upgrade; continuing with installed versions"
    fi
    # An upgrade moves version-stamped install directories, so refresh the shims
    # and this shell's lookup cache before later steps call the new binaries.
    mise reshim >/dev/null 2>&1 || true
    hash -r 2>/dev/null || true

    # Claude's npm package ships the native executable as an optional package.
    # Some npm/mise upgrades finish before its postinstall links that executable;
    # rerunning the documented postinstall is harmless and repairs that state.
    CLAUDE_MISE_ROOT=$(mise where npm:@anthropic-ai/claude-code 2>/dev/null || true)
    CLAUDE_POSTINSTALL=""
    for claude_postinstall_candidate in \
      "$CLAUDE_MISE_ROOT/node_modules/@anthropic-ai/claude-code/install.cjs" \
      "$CLAUDE_MISE_ROOT/lib/node_modules/@anthropic-ai/claude-code/install.cjs"; do
      if [[ -f "$claude_postinstall_candidate" ]]; then
        CLAUDE_POSTINSTALL="$claude_postinstall_candidate"
        break
      fi
    done
    if [[ -n "$CLAUDE_POSTINSTALL" ]]; then
      (
        cd "$(dirname "$CLAUDE_POSTINSTALL")"
        mise exec npm:@anthropic-ai/claude-code -- node install.cjs
      )
    fi
    mise reshim >/dev/null 2>&1 || true
    hash -r 2>/dev/null || true
    bash scripts/configure-docker-plugins.sh
    if command -v claude &>/dev/null && ! claude --version &>/dev/null; then
      warning "Claude installed but its platform-native executable is unavailable"
    fi

    info "Pruning mise tools not listed in config..."
    if ! mise prune --yes; then
      warning "mise prune failed; continuing"
    fi
  else
    warning "mise not found, skipping tool installation"
  fi

else
  skip "Mise Tool Installation"
fi

banner "SETUP SYMLINKS"
if $DO_SYMLINKS; then

  info "Creating symbolic links for configuration files..."

  symlink() {
    local source="$1"
    local target="$HOME/${2:-$1}"
    local want_link="$PWD/$source"

    # Skip if symlink already points to the correct target
    if [[ -L "$target" ]] && [[ "$(readlink "$target")" == "$want_link" ]]; then
      info "Symlink already correct: $target"
      return 0
    fi

    # Backup existing non-symlink file or directory before overwriting
    if [[ -e "$target" ]] && [[ ! -L "$target" ]]; then
      local backup
      backup="${target}.bak.$(date +%s)"
      warning "Backing up existing: $target -> $backup"
      mv "$target" "$backup"
    fi

    # Remove existing symlink if it points elsewhere
    if [[ -L "$target" ]]; then
      rm -f "$target"
    fi

    mkdir -p "$(dirname "$target")"
    ln -sf "$want_link" "$target"
  }

  # Symlink dotfiles and Brewfile
  info "Linking dotfiles and Brewfile..."
  if [[ -L "$HOME/.DS_Store" && "$(readlink "$HOME/.DS_Store")" == "$PWD/.DS_Store" ]]; then
    rm -f "$HOME/.DS_Store"
    info "Removed stale .DS_Store symlink from $HOME"
  fi
  while IFS= read -r file; do
    symlink "${file#./}"
  done < <(/usr/bin/find . -mindepth 1 -maxdepth 1 \( -type f -o -type l \) \( -name '.*' -o -name 'Brewfile' \) \! -name '.DS_Store' \! -name '.memories' \! -name '.handouts')

  # Replace a legacy whole-directory symlink with a private real directory in
  # $HOME and move any untracked credentials/transcripts/caches out of this
  # public repository before symlinking individual tracked config files.
  migrate_private_state_dir() {
    local rel="$1"
    local src="$PWD/$rel"
    local dst="$HOME/$rel"
    local entry base tracked
    if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
      rm -f "$dst"
    fi
    mkdir -p "$dst"
    chmod 700 "$dst"
    if [[ -d "$src" ]]; then
      while IFS= read -r -d '' entry; do
        base=$(basename "$entry")
        tracked=$(git ls-files -- "$rel/$base")
        if [[ -z "$tracked" ]]; then
          if [[ ! -e "$dst/$base" && ! -L "$dst/$base" ]]; then
            mv -- "$entry" "$dst/$base"
            info "Migrated private local state out of dotfiles: ~/$rel/$base"
          fi
        fi
      done < <(/usr/bin/find "$src" -mindepth 1 -maxdepth 1 -print0)
    fi
  }

  # Symlink hidden directories (excluding client dirs that hold live credentials/history)
  info "Linking hidden directories..."
  while IFS= read -r dir; do
    symlink "${dir#./}"
  done < <(/usr/bin/find . -mindepth 1 -maxdepth 1 -type d -name '.*' \! -name '.config' \! -name '.git' \! -name '.github' \! -name '.claude' \! -name '.codex' \! -name '.memories' \! -name '.handouts' \! -name '.pi')

  # Keep agent credentials, local overrides, and conversation transcripts in real
  # private directories under $HOME rather than inside the public dotfiles repo.
  migrate_private_state_dir .claude
  symlink .claude/settings.json .claude/settings.json
  symlink .claude/keybindings.json .claude/keybindings.json
  symlink .agents/skills .claude/skills

  migrate_private_state_dir .codex
  symlink .agents/AGENTS.md .codex/AGENTS.md
  symlink .codex/hooks.json .codex/hooks.json
  mkdir -p "$HOME/.codex/skills"
  chmod 700 "$HOME/.codex/skills"
  symlink .agents/skills/bonsai .codex/skills/bonsai

  # Keep account credentials and conversation history in Google's own directory.
  symlink .agents/AGENTS.md .gemini/AGENTS.md
  symlink .agents/antigravity/skills.json .gemini/config/skills.json
  symlink .agents/antigravity/hooks.json .gemini/config/hooks.json

  # Symlink .config directories (skipping opencode, tokscale, and macOS-only apps on Linux)
  if [[ -d .config ]]; then
    info "Linking .config directories..."
    if $IS_DARWIN; then
      while IFS= read -r dir; do
        symlink "$dir"
      done < <(/usr/bin/find .config -mindepth 1 -maxdepth 1 -type d \! -name 'opencode' \! -name 'tokscale')
    else
      while IFS= read -r dir; do
        symlink "$dir"
      done < <(/usr/bin/find .config -mindepth 1 -maxdepth 1 -type d \! -name 'opencode' \! -name 'tokscale' \! -name 'flash' \! -name 'karabiner' \! -name 'alacritty' \! -name 'ollama')
    fi
    migrate_private_state_dir .config/tokscale
    symlink .config/tokscale/settings.json .config/tokscale/settings.json
  else
    info "No .config directory found, skipping"
  fi

  # Harden local shell history and SSH ControlMaster socket directory permissions.
  [[ ! -e "$HOME/.zsh_history" ]] || chmod 600 "$HOME/.zsh_history"
  [[ ! -d "$HOME/.ssh/cm" ]] || chmod 700 "$HOME/.ssh/cm"

  # claude-week reads the status-line cache. Leave a real file in ~/.local/bin
  # alone; only create the link when the path is missing or already a symlink.
  mkdir -p "$HOME/.local/bin"
  claude_week="$HOME/.local/bin/claude-week"
  if [[ -L "$claude_week" || ! -e "$claude_week" ]]; then
    ln -sfn "$PWD/scripts/claude-week" "$claude_week"
    info "Linked claude-week into ~/.local/bin"
  else
    warning "Leaving existing claude-week in place: $claude_week"
  fi

else
  skip "Symlinking Dotfiles"
fi

if $IS_DARWIN && $DO_OLLAMA; then
  if command -v brew &>/dev/null && command -v ollama &>/dev/null; then
    info "Pinning Ollama to loopback (127.0.0.1:11434) with empty CORS origins..."
    launchctl setenv OLLAMA_HOST "127.0.0.1:11434"
    launchctl setenv OLLAMA_ORIGINS ""
    info "Starting Ollama and installing local models..."
    node scripts/configure-ollama.mjs
  else
    warning "Ollama is not installed; install the Brewfile before configuring local models"
  fi
fi

banner "SETUP AGENT CONTINUITY"
if command -v codex &>/dev/null; then
  codex features enable hooks
  codex features disable memories
  info "Enabled tracked Codex hooks and disabled native memory in favor of committed project docs"
  if ! command -v node &>/dev/null; then
    warning "Node.js not found; cannot configure Codex hook trust"
  elif [[ ! -f "$HOME/.codex/hooks.json" ]]; then
    warning "Codex hooks are not linked at $HOME/.codex/hooks.json; skipping trust configuration"
  else
    node "$PWD/scripts/configure-codex-hooks.mjs" "$PWD"
  fi
else
  warning "Codex not found; cannot configure hooks or disable its native memory"
fi

banner "SETUP AGENT MCP SERVERS"
if command -v agy &>/dev/null; then
  agy mcp add semble -- uvx --from "$SEMBLE_UVX_PACKAGE" semble
  info "Configured Antigravity MCP server: semble ${SEMBLE_VERSION}"
fi

if command -v jq &>/dev/null; then
  if command -v codex &>/dev/null; then
    while IFS= read -r mcp_name; do
      codex mcp remove "$mcp_name"
    done < <(codex mcp list --json | jq -r '.[].name')

    codex mcp add semble -- uvx --from "$SEMBLE_UVX_PACKAGE" semble
    info "Configured Codex MCP servers: semble ${SEMBLE_VERSION}"
  else
    warning "Codex not found; skipping Codex MCP configuration"
  fi

  CLAUDE_USER_CONFIG="$HOME/.claude.json"
  CLAUDE_USER_CONFIG_TMP="${CLAUDE_USER_CONFIG}.tmp.$$"
  mkdir -p "$(dirname "$CLAUDE_USER_CONFIG")"

  if [[ -f "$CLAUDE_USER_CONFIG" ]]; then
    jq --arg semble_package "$SEMBLE_UVX_PACKAGE" '
      .mcpServers = {
        "semble": {
          "type": "stdio",
          "command": "uvx",
          "args": ["--from", $semble_package, "semble"]
        }
      }
      | if (.projects | type) == "object" then
          .projects |= with_entries(
            if (.value | type) == "object" then .value.mcpServers = {} else . end
          )
        else . end
    ' "$CLAUDE_USER_CONFIG" >"$CLAUDE_USER_CONFIG_TMP"
  else
    jq -n --arg semble_package "$SEMBLE_UVX_PACKAGE" '{
      "mcpServers": {
        "semble": {
          "type": "stdio",
          "command": "uvx",
          "args": ["--from", $semble_package, "semble"]
        }
      }
    }' >"$CLAUDE_USER_CONFIG_TMP"
  fi

  chmod 600 "$CLAUDE_USER_CONFIG_TMP"
  mv "$CLAUDE_USER_CONFIG_TMP" "$CLAUDE_USER_CONFIG"
  info "Configured Claude user MCP servers: semble ${SEMBLE_VERSION}"
else
  warning "jq not found; skipping Claude user MCP configuration"
fi

banner "SETUP NEOVIM"
if $DO_NEOVIM; then

  if command -v nvim &>/dev/null; then
    # Clean plugins with local changes before sync (prevents merge conflicts).
    # lazy.nvim generates doc/tags itself, untracked wherever a plugin does not
    # ignore it, so that file alone is not a local change.
    LAZY_PLUGINS_DIR="$HOME/.local/share/nvim/lazy"
    if [[ -d "$LAZY_PLUGINS_DIR" ]]; then
      cleaned=0
      for plugin_dir in "$LAZY_PLUGINS_DIR"/*/; do
        [[ -d "$plugin_dir/.git" ]] || continue
        if ! git -C "$plugin_dir" diff --quiet 2>/dev/null ||
          ! git -C "$plugin_dir" diff --cached --quiet 2>/dev/null ||
          [[ -n $(git -C "$plugin_dir" status --porcelain -- . ':(exclude)doc/tags' 2>/dev/null) ]]; then
          warning "Found local changes in $(basename "$plugin_dir"), cleaning..."
          rm -rf "$plugin_dir"
          ((cleaned++)) || true
        fi
      done
      [[ $cleaned -gt 0 ]] && info "Cleaned $cleaned plugin(s) with local changes"
    fi

    # lazy.nvim auto-installs from init.lua, then syncs all plugins.
    # After Lazy sync, block until mason-tool-installer and mason-nvim-dap
    # finish their background installs — otherwise +qa aborts mid-install
    # (delve, codelldb, etc). The 5s sleep is a grace period so the installers
    # can queue their work; the previous version polled get_installed_packages()
    # which never includes first-time installs, so the wait short-circuited.
    info "Syncing Neovim plugins (lazy.nvim + Mason)..."
    nvim --headless \
      "+Lazy! sync" \
      "+lua vim.wait(5000); vim.wait(600000, function() local ok,r=pcall(require,'mason-registry'); if not ok then return true end; for _,p in ipairs(r.get_all_packages()) do if p:is_installing() then return false end end; return true end, 500)" \
      +qa || true
    echo
  else
    warning "Neovim not found, skipping plugin installation"
  fi

else
  skip "Neovim Setup"
fi

banner "SETUP ZSH"
if $DO_ZSH; then

  if command -v zsh &>/dev/null; then
    set_default_zsh_shell

    # zinit auto-installs from .zshrc; interactive mode sources plugin definitions,
    # then burst the scheduler to force turbo-mode plugins to load at once
    info "Installing zsh plugins (zinit bootstraps from .zshrc)..."
    zsh -ic '@zinit-scheduler burst || true' 2>/dev/null || true
  else
    warning "zsh not found, skipping plugin installation"
  fi

else
  skip "ZSH Plugins"
fi

banner "SETUP MACOS"
if $DO_MACOS; then

  # Flash runs the preference commands in [startup] run of .config/flash/flash.toml
  # at launch or through `flash startup run`. Removing one leaves its last value.
  # Sudo-only settings and sandboxed app containers stay here.

  ensure_sudo

  info "TextEdit Configuration"
  defaults write com.apple.TextEdit RichText -int 0

  info "Security Settings"
  sudo defaults write /Library/Preferences/com.apple.loginwindow LoginwindowSecurityImmediateLock -bool true

  info "Application Firewall & Stealth Mode (Default-Deny Inbound)"
  sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on
  sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setstealthmode on
  sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setblockall on
  sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setallowsigned off
  sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setallowsignedapp off
  # Purge all legacy per-app inbound allow/block rules (python3, ruby, smbd, sshd, Spotify, etc.)
  # so even temporarily toggling --setblockall off never re-exposes stale allowlist entries.
  while IFS= read -r fw_app; do
    [[ -n "$fw_app" ]] || continue
    sudo /usr/libexec/ApplicationFirewall/socketfilterfw --remove "$fw_app" >/dev/null 2>&1 || true
  done < <(/usr/libexec/ApplicationFirewall/socketfilterfw --listapps 2>/dev/null |
    awk -F' : ' '/^[0-9]+ : /{sub(/[[:space:]]+$/, "", $2); print $2}')

  info "Network Non-Discoverability & Sharing Lockdown"
  # Disable AirPlay Receiver (removes wildcard *:5000 and *:7000 listeners).
  defaults -currentHost write com.apple.controlcenter AirplayRecieverEnabled -bool false
  if lsof -nP -iTCP:5000,7000 -sTCP:LISTEN 2>/dev/null | grep -q ControlCe; then
    killall ControlCenter >/dev/null 2>&1 || true
  fi
  # Disable AirDrop discovery and Handoff/Continuity broadcasts on untrusted networks.
  defaults write com.apple.sharingd DiscoverableMode -string "Off"
  defaults -currentHost write com.apple.coreservices.useractivityd ActivityAdvertisingAllowed -bool false
  defaults -currentHost write com.apple.coreservices.useractivityd ActivityReceivingAllowed -bool false
  # Suppress Bonjour/mDNS multicast host advertisements.
  sudo defaults write /Library/Preferences/com.apple.mDNSResponder.plist NoMulticastAdvertisements -bool true
  # Disable guest logins, guest file sharing, printer sharing, and Remote Apple Events.
  sudo defaults write /Library/Preferences/com.apple.loginwindow GuestEnabled -bool false
  sudo defaults write /Library/Preferences/com.apple.AppleFileServer guestAccess -bool false
  sudo defaults write /Library/Preferences/SystemConfiguration/com.apple.smb.server AllowGuestAccess -bool false
  if command -v cupsctl &>/dev/null; then
    cupsctl --no-share-printers >/dev/null 2>&1 || true
  fi
  sudo systemsetup -setremoteappleevents off >/dev/null 2>&1 || true
  # Prevent Safari from auto-opening downloaded archives/files (best-effort under TCC).
  defaults write com.apple.Safari AutoOpenSafeDownloads -bool false 2>/dev/null || true

  info "Travel Power & FileVault Sleep Hardening"
  sudo pmset -a womp 0 powernap 0 tcpkeepalive 0
  pmset_battery_args=(hibernatemode 25 displaysleep 5)
  pmset_caps="$(pmset -g cap 2>/dev/null || true)"
  if printf '%s\n' "$pmset_caps" | grep -q "destroyfvkeyonstandby"; then
    pmset_battery_args+=(destroyfvkeyonstandby 1)
  fi
  if printf '%s\n' "$pmset_caps" | grep -q "standbydelaylow"; then
    pmset_battery_args+=(standbydelaylow 60 standbydelayhigh 60)
  fi
  sudo pmset -b "${pmset_battery_args[@]}"

  info "Security Posture Audit"
  if ! fdesetup status | grep -q "FileVault is On"; then
    warning "FileVault is NOT enabled — enable full-disk encryption in System Settings"
  fi
  if ! csrutil status | grep -q "enabled"; then
    warning "System Integrity Protection (SIP) is NOT enabled"
  fi
  if ! spctl --status | grep -q "assessments enabled"; then
    warning "Gatekeeper assessments are NOT enabled"
  fi
  if sudo systemsetup -getremotelogin 2>/dev/null | grep -qi "On"; then
    warning "Remote Login (SSH) is enabled on macOS — disable it unless explicitly required"
  fi
  if [[ -f /Library/Objective-See/LuLu/preferences.plist ]] &&
    /usr/libexec/PlistBuddy -c "Print :disabled" /Library/Objective-See/LuLu/preferences.plist 2>/dev/null | grep -qi "true"; then
    warning "LuLu outbound firewall is installed but paused — click LuLu in the menu bar -> Enable"
  fi

  info "Wallpaper and Screen Saver Configuration"
  if command -v python3 &>/dev/null; then
    wallpaper_rc=0
    wallpaper_out=$(python3 -B scripts/configure-wallpaper.py 2>&1) || wallpaper_rc=$?
    case "$wallpaper_rc" in
      0)
        if [[ -n "$wallpaper_out" ]]; then
          info "$wallpaper_out"
        fi
        ;;
      2)
        warning "${wallpaper_out:-Hobbiton video not found in Google Drive; skipping wallpaper setup}"
        ;;
      *)
        warning "${wallpaper_out:-Wallpaper setup failed; continuing}"
        ;;
    esac
  else
    warning "python3 not found; skipping wallpaper setup"
  fi

else
  skip "System Configuration"
fi

banner "SETUP COMPLETE"
info "You may need to log out and back in for some changes to take full effect."
info "Script completed at: $(date '+%Y-%m-%d %H:%M:%S')"
echo
