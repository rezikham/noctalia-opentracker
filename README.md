# OpenTracker — Noctalia plugin

Shows AI usage limits in the Noctalia bar and detail panel, powered by the
[OpenTracker CLI](https://github.com/) (`opentracker`).

Providers: `opencode-go`, `opencode-zen` (balance), `codex`, `claude`,
`antigravity`. The bar pill shows the selected window per provider
(used % by default); clicking opens a panel with every usage window,
progress bars, and reset countdowns.

## Install

Requires Noctalia v5 and the `opentracker-cli` dependency. Copy this
directory to `~/.local/share/noctalia/plugins/opentracker/`, then enable
`rezikham/opentracker` and add the `opentracker` widget to your bar.

## Settings

- `providers` — which providers to fetch
- `refresh_seconds` — polling interval (default 300)
- `windows` — per-provider window shown in the bar
- `usage_mode` — `used` or `remaining`

Manual refresh:

```
noctalia msg plugin rezikham/opentracker:bar all refresh
```

MIT licensed.
