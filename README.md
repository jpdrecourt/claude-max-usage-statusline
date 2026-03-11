# claude-statusline

A status line script for [Claude Code](https://docs.anthropic.com/en/docs/claude-code)
that shows token usage, context window fill, and **rate-limit consumption**
with time-to-reset — all color-coded so you know at a glance where you stand.

```
my-project (main)  in:42.3k  out:3.1k  ctx:27%  18%/5h(~3h12m)  34%/7d(~5d2h)
```

## What it shows

| Section | Source | Example |
|---------|--------|---------|
| **Directory** (bold blue) | Working directory basename | `my-project` |
| **Branch** (bold yellow) | Current git branch | `(main)` |
| **Tokens** (dim) | Input/output token counts | `in:42.3k  out:3.1k` |
| **Context** (colored) | % of context window used | `ctx:27%` |
| **5h rate limit** (colored) | 5-hour utilization + time to reset | `18%/5h(~3h12m)` |
| **7d rate limit** (colored) | 7-day utilization + time to reset | `34%/7d(~5d2h)` |

Colors: green below 50%, yellow 50-79%, red 80%+.

Rate-limit data is fetched from the Anthropic OAuth API and cached for
90 seconds, so the script stays fast. If a fetch fails, it falls back
to the last known values — the display never goes blank.

## Requirements

- `jq`, `curl`, `git`
- A Claude Code session signed in via OAuth (the script reads the token
  from `~/.claude/.credentials.json`)

## Install

1. Copy `statusline-command.sh` somewhere permanent:

```bash
cp statusline-command.sh ~/.claude/statusline-command.sh
```

2. Add this to your `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "bash ~/.claude/statusline-command.sh"
  }
}
```

That's it. Restart Claude Code and the status line appears.

## Platform notes

Tested on Windows (Git Bash / MINGW). Should work on Linux and macOS —
the script handles both GNU and BSD `date`/`stat` variants — but this
hasn't been tested yet. Reports and fixes welcome.

## How it works

Claude Code pipes a JSON blob to the status line command on every
render. The script reads workspace info and token counts from that JSON.

For rate limits, it calls the Anthropic OAuth usage endpoint using the
access token from `~/.claude/.credentials.json`. The response is cached
in `/tmp/claude-statusline-usage.json` so repeated renders don't
hammer the API. The cache TTL is 90 seconds — adjustable via the
`CACHE_TTL` variable in the script.

## License

MIT
