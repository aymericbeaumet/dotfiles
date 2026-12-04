# macOS & workstation security

This document covers the host, network, and AI-agent hardening enforced automatically by `setup.sh` and the tracked configs in this repository, along with every tradeoff and reversible override.

## Why both Native Firewall + LuLu?

- **macOS Application Firewall (`socketfilterfw`) = INBOUND ONLY.** It silently drops unsolicited incoming probes and blocks all incoming connections to user-space apps (`--setblockall on`), but has **zero outbound filtering**.
- **LuLu (`cask 'lulu'`) = OUTBOUND ONLY.** It has **zero inbound filtering**, but monitors and gates unexpected outbound connections from newly introduced binaries, compromised `npm`/`pip` install scripts, or rogue AI-agent tool calls.
- Together they form a complete bidirectional firewall with **zero overlap**. With LuLu's defaults (`allowApple`, `allowInstalled`, `allowLocalHost`, `allowDNS`, prompt mode), existing apps pass silently and only brand-new binaries prompt. If you prefer not to manage outbound prompts, remove it with `brew uninstall --cask lulu` and remove `cask 'lulu'` from `Brewfile`.

## Hardened Defaults, Tradeoffs & Reversible Overrides

Every setting below is applied automatically by `setup.sh` on macOS (zero manual clicks except approving LuLu's System Extension once in **System Settings → Privacy & Security** and clicking **LuLu → Enable**).

| Control | What `setup.sh` enforces | Daily-use tradeoff | Reversible 1-line override (when needed) |
|---|---|---|---|
| **Inbound firewall (block all)** | `socketfilterfw --setglobalstate on --setstealthmode on --setblockall on --setallowsigned off --setallowsignedapp off` + purges every legacy per-app allow rule (`python3`, `ruby`, `smbd`, `sshd`, `cupsd`, `Spotify`, `ControlCenter`, `sharingd`, `rapportd`, `remoted`) | Blocks **all** unsolicited incoming network connections (LAN/Wi-Fi/WAN): inbound AirDrop, AirPlay Receiver, Continuity/Handoff/Sidecar over Wi-Fi, LAN preview of local dev servers (`0.0.0.0:3000`), SMB/SSH into the Mac. **Zero impact** on outbound browsing, WireGuard/NetBird VPN, SSH/Mosh to servers, Colima/Docker, or `127.0.0.1` localhost dev servers. | Temporarily relax: `sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setblockall off` |
| **Outbound firewall (`LuLu`)** | Installed via `Brewfile` (`cask 'lulu'`); `setup.sh` warns if installed but paused | Prompts once when a brand-new binary tries to make an outbound connection. | Pause via menu bar (**LuLu → Disable**) or remove (`brew uninstall --cask lulu`). |
| **AirPlay Receiver** | `defaults -currentHost write com.apple.controlcenter AirplayRecieverEnabled -bool false` (reloads `ControlCenter` if `5000`/`7000` still listening) | Cannot mirror an iPhone/iPad screen onto the Mac over Wi-Fi. | System Settings → General → AirDrop & Handoff → **AirPlay Receiver** |
| **AirDrop** | `defaults write com.apple.sharingd DiscoverableMode -string "Off"` | Mac is invisible to nearby AirDrop senders by default. | Toggle transiently to *Contacts Only* in Control Center. |
| **Handoff & Continuity ads** | `ActivityAdvertisingAllowed = false`, `ActivityReceivingAllowed = false` on `com.apple.coreservices.useractivityd` | Disables Handoff / Universal Clipboard broadcasts over BLE/Wi-Fi. | `defaults -currentHost write com.apple.coreservices.useractivityd ActivityAdvertisingAllowed -bool true` (and `ActivityReceivingAllowed`) |
| **Bonjour / mDNS** | `NoMulticastAdvertisements = true` on `/Library/Preferences/com.apple.mDNSResponder.plist` | Mac stops broadcasting its hostname/services to local Wi-Fi peers (`.local` discovery of this Mac disabled; outbound DNS/mDNS lookups still work). | `sudo defaults write /Library/Preferences/com.apple.mDNSResponder.plist NoMulticastAdvertisements -bool false` |
| **Sharing & Remote Events** | Guest login, AFP guest, SMB guest, CUPS printer sharing (`cupsctl --no-share-printers`), and Remote Apple Events disabled | No guest access, shared printers, or remote AppleScript events. | `cupsctl --share-printers` (only if explicitly sharing a local printer) |
| **Travel battery sleep (`pmset`)** | `womp 0`, `powernap 0`, `tcpkeepalive 0`, `hibernatemode 3` across power sources; battery `displaysleep 5` | Prevents background network wakeups in a backpack while keeping `hibernatemode 3` (Safe Sleep / Deep Idle) on battery so closed-lid wake works when reconnecting an external monitor or Thunderbolt dock (`hibernatemode 25` powers down RAM and USB-C/Thunderbolt controllers, forcing a lid-open power-button wake). | High-security travel hibernation (breaks closed-lid monitor wake): `sudo pmset -b hibernatemode 25` |
| **Ollama loopback** | `OLLAMA_HOST=127.0.0.1:11434`, `OLLAMA_ORIGINS=""` | Local LLM daemon unreachable from LAN/Wi-Fi peers and cross-origin browser scripts. | `launchctl setenv OLLAMA_HOST 0.0.0.0:11434` (trusted LAN only) |
| **Captive Portal Assistant** | Intentionally **kept enabled** | Required to log into hotel, train, and airport Wi-Fi portals before activating VPN. | Connect to captive portal first, then immediately enable VPN. |
| **Encrypted DNS off-VPN** | Optional manual `.mobileconfig` profile | Without an encrypted DNS profile, pre-VPN captive-portal lookups use the local Wi-Fi DHCP resolver. | Install a signed Cloudflare Security DoH `.mobileconfig` profile in System Settings → VPN & Device Management. |
| **Spotify local discovery** | Blocked inbound by `--setblockall on` | Spotify may still open local socket `*:57621` until Local Files discovery is disabled inside Spotify Settings. | Optional: Spotify Settings → disable *Show Local Files* / local devices. |

## Agent & supply-chain containment

- **Codex:** Never bypass hook trust (`--dangerously-bypass-hook-trust` is forbidden by `scripts/check.sh`). Only `~/.codex/hooks.json` is pre-trusted via hash registration in `setup.sh`.
- **Claude Code:** Runs with `sandbox.enabled = true` and explicit `permissions.deny` rules blocking `Read`/`Edit`/`Write` on `~/.ssh/**`, `~/.zshsecret*`, `~/.config/sops/**`, `~/.codex/auth.json`, `~/.aws/**`, `~/.gnupg/**`, `~/.config/gh/**`, `~/.claude/settings*.json`, shell startup files, and `~/.local/bin/**`.
- **Private local state outside Git:** `setup.sh` migrates `~/.claude`, `~/.codex`, and `~/.config/tokscale` to real `0700` directories in `$HOME` and symlinks only tracked config files, keeping credentials and transcripts out of this public repository.
- **Shell secrets:** `.zshenv` loads `~/.zshsecret` only in interactive shells and only when owned by the user with mode `0600`/`0400`, preventing non-interactive subshells and agent tool calls from inheriting exported secrets.
- **Supply chain:** `.config/mise/config.toml` enforces `minimum_release_age = "3d"`, `paranoid = true`, pinned high-privilege CLIs, and `gitleaks` scanning in both `scripts/check.sh` and CI. `scripts/open-url.sh --untrusted` restricts terminal-triggered links (OSC-8, `tmux-thumbs`) strictly to `http://` and `https://`, and Alacritty disables OSC 52 clipboard writes.
