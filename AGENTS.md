# Dotfiles agent guide

This is the canonical repository instruction file. Keep project guidance here in standard
`AGENTS.md` form; do not add a parallel `CLAUDE.md` or copy these instructions into a
client-specific config.

Keep this `AGENTS.md` current with distilled instructions for agents. Maintain `./docs` as
documentation and context for both humans and agents. After non-trivial work or corrections,
integrate durable lessons into the appropriate surface and revise stale content.

## Working rules

- Prefix shell commands with `rtk` so command output stays concise.
- Preserve unrelated working-tree changes. This is a live home-directory configuration repo.
- Every commit message MUST follow the latest published
  [Conventional Commits specification](https://www.conventionalcommits.org/).
- Work only on the local `main` branch in this checkout. Do not create bonsai worktrees, task
  branches, or pull requests for this repository; this overrides the shared worktree defaults.
  When publishing changes, validate, commit on `main`, and push `main` directly to `origin`.
  Never force-push.
- Run `scripts/check.sh` after material changes. If an unrelated pre-existing change blocks the
  full check, run the relevant focused validators and report the blocker.
- macOS preferences are commands in `[startup] run` of `.config/flash/flash.toml`: Flash
  runs them at launch or through `flash startup run`, never on save. Removing one leaves
  its last value in place. Declare only changes from a fresh Mac. Keep password-dependent
  settings manual; `setup.sh` retains sudo-only system domains and sandboxed app containers.
- Flash status names, colours, links, and hovers live in `.config/flash/flash.toml`
  (`docs/flash-status.md`). Plugins print values only.
  Hovering `aggr` or the headline opens the newsboat list. The Cld/Cdx
  metrics come from Flash's aiproviders plugin. The Agy source reads Gemini's weekly limit
  through the signed-in CLI's `/usage` command.
- Cross-platform user-facing CLIs belong in `.config/mise/config.toml`. Prefer a mise registry
  short name, then `aqua:`, `ubi:`, `npm:`, or `pipx:`.
- Ollama is macOS-only. Homebrew manages its daemon through `Brewfile`.
  `.config/ollama/models.txt` declares its models (`docs/ollama.md`).
- Use Colima for local containers on macOS and native Docker Engine on Linux. Colima's macOS VM
  integration is an explicit Homebrew exception; keep the Docker CLI in mise. On Apple Silicon,
  prefer VZ, virtiofs, and Rosetta. Read `docs/containers.md` before changing runtime or storage.
- Keep client-neutral guidance and Agent Skills under `AGENTS.md` and `.agents/skills/`.
  Client-specific settings may adapt native hooks, MCP syntax, or discovery paths, but must not
  become a second source of behavioral instructions.
- When updating agent behavior, audit shared defaults, affected skills, and their client adapters
  together for conflicting scope, approval, and completion rules. Replace conflicting guidance
  at its canonical source; keep model selection and machine-local settings separate from prompting
  changes. Read `docs/agent-guidance.md` for the configuration boundaries.
- Claude Code, Codex CLI, and Antigravity CLI are the supported agent clients. Semble is their only globally
  configured MCP server; keep retired client state private and outside managed setup.
- For shell completion changes, read `docs/zsh-completion.md`. Validate actual Tab completion
  after deferred plugins load, including Git aliases and switching repositories.
- Pane context comes from terminal titles only: every program reports through OSC 2 and tmux
  shows `#{pane_title}` on the pane border. Do not add agent hooks, tmux options, or process
  matching for pane state; read `docs/terminal-titles.md`.
- For shell startup or prompt changes, read `docs/zsh-performance.md`: precmd hooks write to
  `/dev/tty`, tool integrations load through `_dotfiles_cached_source`, and nothing new may
  spawn a process before every prompt. Run `scripts/zsh-latency.sh` afterwards.

## Privacy and publication

- Treat this repository and its Git history as public. Keep credentials, including encrypted
  secret stores, and personal or machine-local data outside Git. This includes shell and terminal
  history, chat and agent transcripts, logs, caches, app databases, saved sessions, account and
  environment inventories, personal contact details, private hostnames, and absolute personal
  paths or symlink targets. Use synthetic fixtures, portable paths, and GitHub's noreply address
  for the owner's Git author and committer metadata.
- Before staging, review tracked and untracked candidates. Before committing, review the staged
  filenames, contents, and symlink targets. Before pushing, review each outgoing commit and its
  metadata, including files added and removed within the outgoing history.
- If sensitive data appears in outgoing history, stop publishing and report its location without
  quoting the value. Treat previously published credentials as exposed and verify revocation or
  rotation separately from history cleanup.

## Supported machines

This repo is the single source of truth for two machines. A shared change that works on only one
is a bug.

- **macOS:** MacBook Pro, Apple M4 Pro (`arm64`), with the only GUI/display environment.
- **Linux:** Minisforum MS-A2, Debian (`x86_64`), headless.

Aim for identical behavior on both. Never hardcode an architecture or Homebrew-only path for a
shared tool. Prefer feature detection (`command -v`) and explicitly gate unavoidable divergence:

```bash
if [[ "$(uname -s)" == "Darwin" ]]; then
  # macOS-only
fi

if command -v apt-get >/dev/null 2>&1; then
  # Debian/Ubuntu-only
fi
```

GUI apps and macOS-only tooling belong in `Brewfile`; `brew bundle` must never run on Linux.
System bootstrappers and OS packages belong in `setup.sh`. Route clipboard and URL-opening work
through `scripts/clip.sh` and `scripts/open-url.sh` instead of calling `pbcopy` or `open`
directly.

`setup.sh` must remain safe to rerun from either machine and keep its existing Darwin/Debian
guards for Homebrew, macOS defaults, and APT.
