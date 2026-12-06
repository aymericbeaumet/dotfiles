# Flash status bar

Names, colours, links, and hovers live in `.config/flash/flash.toml`. A plugin
or a source prints the value beside a name and nothing else.

The feed is `#[label]aggr` plus `#{flash.feed.label}`, the rotating
headline. Hovering either one opens `[popup.feed]`, the resident newsboat
list. The parenthesised source after each headline is the item's RSS
`<source>`, which aggr writes as `youtube.com/@channel` or a domain; change how
a publisher reads in aggr, not here.
CPU, MEM, NET, and BAT are the same shape inside `#[popup=btop]`:
`#[label]CPU` plus `#{p-3:flash.sysinfo.cpu_label}`. `p-3` keeps a percentage
three cells wide and `p-4` does the same for the network rate. Battery charge
is not padded. Disks stay off the bar; the btop popup already shows them.

The clock is `#[popup=date]` and reads like `Thu Oct 15 18:55`: short weekday,
three-letter month, day, and 24-hour time. Clicking it opens the built-in
calendar.

## Quotas

Cld, Cdx, and Agy are drawn by this repository and fetched by Flash's
individual `claude`, `codex`, and `antigravity` plugins.

The names, the `#[label]` colour, the usage-page links, and the tokscale hover
are in `.config/flash/flash.toml`. Each plugin prints only the metric
(`6%↻22h`) as `#{flash.claude.quota}`, `#{flash.codex.quota}`, and
`#{flash.antigravity.quota}`. Clicking Agy runs `scripts/open-agy-usage.sh`,
which reads the active Google account from `~/.gemini/google_accounts.json` and
opens Google's Models & Usage page with `authuser`.

A reading stays until a newer sample replaces it. A failed fetch or an
expired token keeps the last percentage. Every window is
weekly, so once a stored reset passes the window rolls forward: the quota shows
full (`99%`, capped like the system labels) and the countdown points at the
following reset. An em dash means that provider has never produced a weekly
window.

Each provider is read with what its own CLI already stored, so nothing in
this repository feeds the plugins. Claude is a read-only request to
Anthropic's usage endpoint with the OAuth access token Claude Code keeps in
the login keychain (`~/.claude/.credentials.json` fallback). Codex comes from
`codex app-server`. Antigravity comes from `agy -p /usage --output-format json`
(`gemini-weekly` bucket). Plugins never refresh or write tokens: Claude readings
stop refreshing when the access token expires, and running `claude` renews it.
tokscale behind the hover is optional and independent of the numbers. State is
stored per plugin as `quota.json` under
`~/Library/Application Support/Flash/Plugins/<plugin>/`, mode 0600, percentages
and reset times only.
