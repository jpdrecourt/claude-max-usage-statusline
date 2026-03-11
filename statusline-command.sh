#!/usr/bin/env bash
# Claude Code status line
#
# Shows: directory (branch)  in:Xk  out:Xk  ctx:N%  N%/5h(~Xh)  N%/7d(~Xd)
#
# Colors: green <50%, yellow 50-79%, red 80%+
# Rate-limit data is cached in /tmp and refreshed every ~90s.
#
# Requirements: jq, curl, git

input=$(cat)
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd')

dir=$(basename "$cwd")

branch=$(git -C "$cwd" --no-optional-locks branch --show-current 2>/dev/null)
if [ -n "$branch" ]; then
  branch_str=" ($branch)"
else
  branch_str=""
fi

# Format a raw integer as a human-readable token count (e.g. 12300 -> "12.3k")
fmt_tokens() {
  local n="$1"
  if [ "$n" -ge 1000000 ] 2>/dev/null; then
    awk "BEGIN { printf \"%.1fM\", $n/1000000 }"
  elif [ "$n" -ge 1000 ] 2>/dev/null; then
    awk "BEGIN { printf \"%.1fk\", $n/1000 }"
  else
    echo "${n:-0}"
  fi
}

tok_in=$(echo "$input" | jq -r '.context_window.total_input_tokens  // empty')
tok_out=$(echo "$input"| jq -r '.context_window.total_output_tokens // empty')

ctx_used=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
ctx_window=$(echo "$input" | jq -r '.context_window.context_window_size // empty')

usage_str=""
if [ -n "$tok_in" ] || [ -n "$tok_out" ]; then
  in_fmt=$(fmt_tokens "${tok_in:-0}")
  out_fmt=$(fmt_tokens "${tok_out:-0}")
  usage_str="  in:${in_fmt}  out:${out_fmt}"
fi

# Context window utilization — colored by severity
ctx_str=""
if [ -n "$ctx_used" ]; then
  ctx_int=$(printf '%.0f' "$ctx_used")
  if [ "$ctx_int" -ge 80 ]; then
    ctx_color='\033[01;31m'   # bold red
  elif [ "$ctx_int" -ge 50 ]; then
    ctx_color='\033[01;33m'   # bold yellow
  else
    ctx_color='\033[01;32m'   # bold green
  fi
  ctx_str=$(printf '  %bctx:%s%%\033[02;37m' "$ctx_color" "$ctx_int")
elif [ -n "$ctx_window" ]; then
  ctx_str=$(printf '  \033[02;37mctx:--\033[02;37m')
fi

# --- Rate-limit usage from Anthropic OAuth API ---
# Cached in /tmp, refreshed every CACHE_TTL seconds.
# Falls back to last known values if fetch fails.

LAST_FILE="/tmp/claude-statusline-usage.json"
CACHE_TTL=90
rate_str=""

# Locate credentials file (Claude Code stores OAuth tokens here)
if [ -n "$HOME" ]; then
  CREDS_FILE="$HOME/.claude/.credentials.json"
else
  CREDS_FILE="$USERPROFILE/.claude/.credentials.json"
fi

# Only fetch if cache is missing or stale
need_fetch=true
if [ -f "$LAST_FILE" ]; then
  # stat -c works on Linux/MINGW, stat -f on macOS
  file_epoch=$(stat -c %Y "$LAST_FILE" 2>/dev/null || stat -f %m "$LAST_FILE" 2>/dev/null)
  now_epoch=$(date +%s)
  if [ -n "$file_epoch" ]; then
    age=$(( now_epoch - file_epoch ))
    if [ "$age" -lt "$CACHE_TTL" ]; then
      need_fetch=false
    fi
  fi
fi

if [ "$need_fetch" = true ] && [ -f "$CREDS_FILE" ]; then
  token=$(jq -r '.claudeAiOauth.accessToken // empty' "$CREDS_FILE" 2>/dev/null)
  if [ -n "$token" ]; then
    fresh=$(curl -s --max-time 3 \
      "https://api.anthropic.com/api/oauth/usage" \
      -H "Authorization: Bearer $token" \
      -H "anthropic-beta: oauth-2025-04-20" 2>/dev/null)
    if echo "$fresh" | jq -e '.five_hour.utilization' >/dev/null 2>&1; then
      echo "$fresh" > "$LAST_FILE"
    else
      touch "$LAST_FILE" 2>/dev/null   # reset TTL even on failure
    fi
  fi
fi

# Read best available data (fresh or last-known)
if [ -f "$LAST_FILE" ]; then
  h5=$(jq -r '.five_hour.utilization // empty' "$LAST_FILE" 2>/dev/null)
  d7=$(jq -r '.seven_day.utilization // empty' "$LAST_FILE" 2>/dev/null)
  if [ -n "$h5" ] && [ -n "$d7" ]; then
    h5_int=$(printf '%.0f' "$h5")
    d7_int=$(printf '%.0f' "$d7")

    color_for() {
      local v=$1
      if [ "$v" -ge 80 ]; then echo '\033[01;31m'
      elif [ "$v" -ge 50 ]; then echo '\033[01;33m'
      else echo '\033[01;32m'
      fi
    }

    # Time remaining until a rate-limit window resets
    ttl_for() {
      local ts="$1"
      if [ -z "$ts" ]; then echo ""; return; fi
      # Strip fractional seconds and normalize timezone offset for date -d
      local clean=$(echo "$ts" | sed 's/\.[0-9]*//' | sed 's/\([-+][0-9][0-9]\):\([0-9][0-9]\)$/\1\2/')
      # GNU date uses -d, macOS date uses -jf
      local epoch=$(date -d "$clean" +%s 2>/dev/null || \
                    date -jf "%Y-%m-%dT%H:%M:%S%z" "$clean" +%s 2>/dev/null)
      if [ -z "$epoch" ]; then echo ""; return; fi
      local now=$(date +%s)
      local diff=$(( epoch - now ))
      if [ "$diff" -le 0 ]; then echo ""; return; fi
      local d=$(( diff / 86400 ))
      local h=$(( (diff % 86400) / 3600 ))
      local m=$(( (diff % 3600) / 60 ))
      if [ "$d" -gt 0 ]; then
        echo "(~${d}d${h}h)"
      elif [ "$h" -gt 0 ]; then
        echo "(~${h}h${m}m)"
      else
        echo "(~${m}m)"
      fi
    }

    h5_resets=$(jq -r '.five_hour.resets_at // empty' "$LAST_FILE" 2>/dev/null)
    d7_resets=$(jq -r '.seven_day.resets_at // empty' "$LAST_FILE" 2>/dev/null)
    h5_ttl=$(ttl_for "$h5_resets")
    d7_ttl=$(ttl_for "$d7_resets")

    c5=$(color_for "$h5_int")
    c7=$(color_for "$d7_int")
    rate_str=$(printf '  %b%s%%\033[02;37m/5h%s  %b%s%%\033[02;37m/7d%s' \
      "$c5" "$h5_int" "$h5_ttl" "$c7" "$d7_int" "$d7_ttl")
  fi
fi

printf '\033[01;34m%s\033[00m\033[01;33m%s\033[00m\033[02;37m%s%b%b\033[00m' \
  "$dir" "$branch_str" "$usage_str" "$ctx_str" "$rate_str"
