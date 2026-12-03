# macOS & workstation security

This document covers the host, network, and AI-agent hardening enforced by `setup.sh` and the tracked configs in this repository.

## Hostile-network posture (macOS)

Running `setup.sh` on macOS configures:

- **Application Firewall & Stealth Mode (`socketfilterfw`):** Global firewall enabled, stealth mode enabled (drops unsolicited ICMP/TCP/UDP probes silently), and automatic allowlisting of built-in and downloaded signed software disabled (firewall events flow to macOS Unified Logging under `subsystem == "com.apple.alf"`).
- **Outbound firewall (`LuLu`):** Installed via `Brewfile` (`cask 'lulu'`). Approve its System Extension once in **System Settings → Privacy & Security**, then launch LuLu to monitor and gate unexpected outbound connections from local tools, browsers, and daemons.
- **Non-discoverability on untrusted networks:**
  - AirPlay Receiver disabled (`AirplayRecieverEnabled = false`), eliminating wildcard `*:5000` and `*:7000` listeners (if Control Center still binds `5000`/`7000` before a logout, toggle **System Settings → General → AirDrop & Handoff → AirPlay Receiver** off once).
  - AirDrop discovery set to `Off` (`com.apple.sharingd DiscoverableMode = "Off"`). Switch transiently to Contacts Only from Control Center if needed.
  - Bonjour/mDNS multicast advertisements disabled (`NoMulticastAdvertisements = true`).
  - Guest login and guest AFP/SMB file sharing disabled.
- **Travel physical/sleep protection (`pmset`):**
  - Wake-on-LAN (`womp 0`), Power Nap (`powernap 0`), and sleep TCP keepalive (`tcpkeepalive 0`) disabled across power sources.
  - Battery mode sets `hibernatemode 25` and `displaysleep 5` (plus Intel-only `destroyfvkeyonstandby 1` and `standbydelay{low,high} 60` when reported by `pmset -g cap`) so FileVault keys are purged from RAM when the laptop sleeps away from a charger.
- **Local daemon isolation:** Ollama is pinned to `127.0.0.1:11434` with empty `OLLAMA_ORIGINS`. In Spotify, disable *Show Local Files* / local network discovery if you want to close its local sync port (`*:57621`).
- **Encrypted DNS off-VPN:** Install a signed Cloudflare Security DNS-over-HTTPS `.mobileconfig` profile (or enable encrypted DNS in your VPN client) so queries remain encrypted during captive-portal and pre-VPN transitions.

## Agent & supply-chain containment

- **Codex:** Never bypass hook trust (`--dangerously-bypass-hook-trust` is forbidden by `scripts/check.sh`). Only `~/.codex/hooks.json` is pre-trusted via hash registration in `setup.sh`.
- **Claude Code:** Runs with `sandbox.enabled = true` and explicit `permissions.deny` rules blocking `Read`/`Edit`/`Write` on `~/.ssh/**`, `~/.zshsecret*`, `~/.config/sops/**`, `~/.codex/auth.json`, `~/.aws/**`, `~/.gnupg/**`, `~/.config/gh/**`, `~/.claude/settings*.json`, shell startup files, and `~/.local/bin/**`.
- **Private local state outside Git:** `setup.sh` migrates `~/.claude`, `~/.codex`, and `~/.config/tokscale` to real `0700` directories in `$HOME` and symlinks only tracked config files, keeping credentials and transcripts out of this public repository.
- **Shell secrets:** `.zshenv` loads `~/.zshsecret` only in interactive shells and only when owned by the user with mode `0600`/`0400`, preventing non-interactive subshells and agent tool calls from inheriting exported secrets.
- **Supply chain:** `.config/mise/config.toml` enforces `minimum_release_age = "3d"`, `paranoid = true`, pinned high-privilege CLIs, and `gitleaks` scanning in both `scripts/check.sh` and CI. `scripts/open-url.sh --untrusted` restricts terminal-triggered links (OSC-8, `tmux-thumbs`) strictly to `http://` and `https://`, and Alacritty disables OSC 52 clipboard writes.
