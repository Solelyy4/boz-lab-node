#!/usr/bin/env bash
# =============================================================================
#  tunnel-loop.sh — jaga tunnel awam supaya nod pulih sendiri.
#
#  Pinggy (tanpa akaun) memberi tunnel TCP 60 minit sahaja. Skrip ini
#  memperbaharui tunnel SEBELUM tamat (default 50 minit) dan mengemas kini
#  issue node-status dengan alamat baharu, jadi boz-ssh.sh sentiasa dapat
#  alamat yang masih hidup.
#
#     sudo bash tunnel-loop.sh      # di nod (dijalankan oleh workflow)
# =============================================================================
set -uo pipefail

STATE_DIR="${STATE_DIR:-/var/lib/boz-node}"
RENEW_AFTER="${RENEW_AFTER:-3000}"   # 50 minit
CHECK_EVERY="${CHECK_EVERY:-60}"
REPO_SLUG="${REPO_SLUG:-Solelyy4/boz-lab-node}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOKEN_FILE="${TOKEN_FILE:-/tmp/.tunnel-gh}"
GH_TOKEN="${GH_TOKEN:-$(cat "$TOKEN_FILE" 2>/dev/null || true)}"
export GH_TOKEN

log() { printf '[%s] %s\n' "$(date -u '+%F %T')" "$*"; }

# Tulis semula body issue: kekalkan EXPIRES_UTC/OWNER, tukar PORT/HOST/ssh line.
update_issue() {
  [ -n "${GH_TOKEN:-}" ] || { log "tiada token — issue tidak dikemas kini"; return 0; }
  command -v gh >/dev/null 2>&1 || { log "gh tiada"; return 0; }
  local url host port num body exp owner new
  url="$(cat "$STATE_DIR/url.txt" 2>/dev/null)" || return 0
  [ -n "$url" ] || return 0
  port="$(printf '%s' "$url" | sed -n 's/^ssh -p \([0-9][0-9]*\).*/\1/p')"
  host="$(printf '%s' "$url" | sed -n 's/^ssh -p [0-9]* [^@]*@\(.*\)/\1/p')"
  [ -n "$port" ] && [ -n "$host" ] || return 0
  num="$(gh issue list --repo "$REPO_SLUG" --search 'node-status in:title' --state open \
          --json number --jq '.[0].number' 2>/dev/null)"
  [ -n "$num" ] || { log "tiada issue node-status terbuka"; return 0; }
  body="$(gh issue view "$num" --repo "$REPO_SLUG" --json body --jq '.body' 2>/dev/null)"
  exp="$(printf '%s\n' "$body" | sed -n 's/^EXPIRES_UTC=\([0-9]*\).*/\1/p' | head -1)"
  owner="$(printf '%s\n' "$body" | sed -n 's/^OWNER=//p' | head -1)"
  new="$(printf 'EXPIRES_UTC=%s\nPORT=%s\nHOST=%s\nOWNER=%s\nTUNNEL_RENEWED=%s\nTamat: %s UTC\n\n```\n%s\n```\n' \
        "$exp" "$port" "$host" "$owner" "$(date -u +%s)" \
        "$(date -u -d "@${exp:-0}" '+%F %T')" "$url")"
  if gh issue edit "$num" --repo "$REPO_SLUG" --body "$new" >/dev/null 2>&1; then
    log "issue #$num dikemas kini (port $port, host $host)"
  else
    log "gagal kemas kini issue #$num"
  fi
}

log "tunnel-loop mula (perbaharui setiap ${RENEW_AFTER}s)"
while :; do
  st="$(cat "$STATE_DIR/started" 2>/dev/null || echo 0)"
  now="$(date +%s)"
  age=$(( now - st ))
  if [ "$st" = "0" ] || [ "$age" -ge "$RENEW_AFTER" ]; then
    log "tunnel berumur ${age}s (had ${RENEW_AFTER}s) — perbaharui"
    bash "$HERE/node.sh" restart >/dev/null 2>&1 || log "restart gagal"
    update_issue
  fi
  sleep "$CHECK_EVERY"
done
