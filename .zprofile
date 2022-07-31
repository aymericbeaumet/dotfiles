# Author: Aymeric Beaumet <569243+aymericbeaumet@users.noreply.github.com>
# Github: @aymericbeaumet/dotfiles

export BAT_THEME="Nord"
export CGO_CFLAGS_ALLOW="-Xpreprocessor"
export RIPGREP_CONFIG_PATH="$HOME/.config/ripgrep/rc"

if [ -z "$HOMEBREW_PREFIX" ]; then
  # homebrew
  eval $(/opt/homebrew/bin/brew shellenv)

  # node/npm
  export PATH="/opt/vagrant/bin:/opt/homebrew/opt/node@16/bin:$PATH"
  export PATH="$(npm config get prefix):$PATH"

  # go
  export GOPATH="$HOME/go"
  export PATH="$GOPATH/bin:$PATH"

  # rust/cargo
  export CARGO_HOME="$HOME/.cargo"
  export PATH="$CARGO_HOME/bin:$PATH"

  # ***REMOVED***
  eval "$("$HOME/.***REMOVED***/bin/***REMOVED***" shellenv)"
  export ***REMOVED***_CLI_NO_REPORTING=true
  export ***REMOVED***_CLI_STACKTRACE=true
fi
