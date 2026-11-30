#!/usr/bin/env bash
set -eu

export PATH="$PATH:${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims"

account=$(jq -er '.active | strings | select(contains("@")) | @uri' "$HOME/.gemini/google_accounts.json")
url="https://antigravity.google.com/remote?authuser=$account&settingsOpen=true&settingsScreen=Models"
exec "$(dirname "$0")/open-url.sh" "$url"
