# Author: Aymeric Beaumet <569243+aymericbeaumet@users.noreply.github.com>
# Github: @aymericbeaumet/dotfiles

# the startup files /etc/zprofile, /etc/zshrc, /etc/zlogin and /etc/zlogout will not be run
setopt noglobalrcs

# Source a tool's shell integration from a cache under ~/.cache/zsh. Running the
# generator spawns the tool (10-70 ms each per shell); sourcing the cached output
# costs about nothing. The cache is rebuilt when the binary is newer than it or
# the generator command line changed. See docs/zsh-performance.md.
# Usage: _dotfiles_cached_source <name> <binary> <generator...>
_dotfiles_cached_source() {
  local name=$1 bin=$2 cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/$1.zsh" header
  shift 2
  [[ $bin == */* ]] || bin=${commands[$bin]:-$bin}
  if [[ -s $cache && ! $bin -nt $cache ]] && IFS= read -r header < "$cache" &&
     [[ $header == "# $*" ]]; then
    source "$cache"
    return
  fi
  [[ -d ${cache:h} ]] || command mkdir -p -m 700 -- "${cache:h}"
  local tmp
  tmp=$(umask 077 && command mktemp "${cache}.XXXXXX") || return 1
  if { print -r -- "# $*" && "$@" } > "$tmp"; then
    command chmod 600 -- "$tmp" && command mv -f -- "$tmp" "$cache" || {
      command rm -f -- "$tmp"
      return 1
    }
  else
    command rm -f -- "$tmp"
    return 1
  fi
  source "$cache"
}

# Load optional secret env file only in interactive shells and only when private (0600).
# Non-interactive shells (scripts, builds, AI agent tool calls) must not inherit exported secrets.
if [[ -o interactive && -f "$HOME/.zshsecret" && -O "$HOME/.zshsecret" ]]; then
  case "$(stat -f '%Lp' "$HOME/.zshsecret" 2>/dev/null || stat -c '%a' "$HOME/.zshsecret" 2>/dev/null)" in
    600 | 400) source "$HOME/.zshsecret" ;;
  esac
fi
