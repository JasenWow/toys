#!/usr/bin/env bash
# agent-monitor.sh — Continuously monitor tmux panes for status changes
set -euo pipefail

INTERVAL="${1:-30}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
STATUS_CMD="$SCRIPT_DIR/agent-status.sh"

if ! command -v tmux &>/dev/null || ! tmux list-sessions &>/dev/null; then
  echo "Error: tmux is not running" >&2; exit 1
fi

info()  { printf '\033[36m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*"; }
warn()  { printf '\033[33m[%s] ⚠ %s\033[0m\n' "$(date +%H:%M:%S)" "$*"; }
err()   { printf '\033[31m[%s] ✗ %s\033[0m\n' "$(date +%H:%M:%S)" "$*" >&2; }

echo "Monitoring tmux agents every ${INTERVAL}s. Press Ctrl+C to stop."
echo ""

# Store previous status per pane for change detection
declare -A prev_status

while true; do
  panes=$(tmux list-panes -a -F '#{pane_id}' 2>/dev/null || true)

  if [[ -z "$panes" ]]; then
    err "No panes found"
    sleep "$INTERVAL"
    continue
  fi

  timestamp=$(date +%H:%M:%S)
  changes=0

  for pane_id in $panes; do
    agent=$("$STATUS_CMD" detail "$pane_id" 2>/dev/null | grep "Agent:" | awk '{print $2}' || echo "unknown")
    status=$("$STATUS_CMD" detail "$pane_id" 2>/dev/null | grep "Status:" | awk '{print $2}' || echo "unknown")

    prev="${prev_status[$pane_id]:-}"

    if [[ "$status" != "$prev" ]]; then
      if [[ -n "$prev" ]]; then
        case "$status" in
          error) warn "$pane_id ($agent): $prev → $status" ;;
          idle)  info "$pane_id ($agent): $prev → $status (ready for new task)" ;;
          busy)  info "$pane_id ($agent): $prev → $status (started working)" ;;
          done)  info "$pane_id ($agent): $prev → $status (task completed)" ;;
          *)     info "$pane_id ($agent): $prev → $status" ;;
        esac
        ((changes++))
      fi
      prev_status[$pane_id]="$status"
    fi
  done

  if [[ $changes -eq 0 ]]; then
    printf '\033[90m[%s] No changes\033[0m\n' "$timestamp"
  fi

  sleep "$INTERVAL"
done
