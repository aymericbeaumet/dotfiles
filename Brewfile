# macOS-only software only.
# setup.sh never runs this file on Linux. Cross-platform user-facing CLIs
# belong in .config/mise/config.toml, and OS/system packages belong in setup.sh.

tap 'netbirdio/tap', trusted: true

# Bootstrap formulae (also ensured early in setup.sh). Listed here so
# `brew bundle cleanup` keeps them instead of uninstalling them. These are
# bootstrappers, not the user CLIs that belong in .config/mise/config.toml.
brew 'mise'
brew 'zsh'

# macOS-only tools
brew 'btop'                    # Flash's system monitor popup; mise's aqua build is Linux-only
brew 'colima'                  # macOS VM integration; Docker CLI stays in mise
brew 'docker-credential-helper' # macOS Keychain integration for Docker credentials
brew 'newsboat'                # Flash's news feed popup
brew 'mole'
brew 'netbirdio/tap/netbird'   # NetBird VPN daemon/CLI (required by netbird-ui)
brew 'nowplaying-cli'
brew 'ollama'                  # Local model daemon, managed by Homebrew services
brew 'xcodegen'                # Generate Xcode projects from YAML specifications

# macOS GUI applications
cask 'alacritty'
cask 'aws-vpn-client'
cask 'beeper'
cask 'chatgpt'                 # ChatGPT desktop app
cask 'claude'
cask 'discord'
cask 'firefox'
cask 'font-fira-code-nerd-font'
cask 'google-chrome'
cask 'google-drive'
cask 'karabiner-elements'
cask 'linear'
cask 'lulu'                    # Open-source outbound macOS firewall (Objective-See)
cask 'netbirdio/tap/netbird-ui'
cask 'protonvpn'
cask 'slack'
cask 'spotify'
cask 'whatsapp'
