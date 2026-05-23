#!/usr/bin/env bash
# agent-status.sh — Query and manage AI coding agents in tmux panes
set -euo pipefail

# ─── Configuration ───────────────────────────────────────────────
CAPTURE_LINES=80
DETAIL_LINES=30
STATUS_CACHE_SECS=10

# ─── Helpers ─────────────────────────────────────────────────────
info()  { printf '\033[36m→ %s\033[0m\n' "$*"; }
warn()  { printf '\033[33m⚠ %s\033[0m\n' "$*"; }
err()   { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; }

# Check if tmux is available
require_tmux() {
  if ! command -v tmux &>/dev/null; then
    err "tmux is not installed"; exit 1
  fi
  if ! tmux list-sessions &>/dev/null; then
    err "no tmux sessions running"; exit 1
  fi
}

# ─── Pane Discovery ──────────────────────────────────────────────

# Get all pane IDs in the current session (or all sessions)
get_panes() {
  local session="${1:-}"
  if [[ -n "$session" ]]; then
    tmux list-panes -t "$session" -F '#{pane_id}' 2>/dev/null
  else
    tmux list-panes -a -F '#{pane_id}' 2>/dev/null
  fi
}

# Detect what agent is running in a pane
detect_agent() {
  local pane_id="$1"
  local pid
  pid=$(tmux list-panes -F '#{pane_id} #{pane_pid}' -f "#{m:${pane_id},#{pane_id}}" 2>/dev/null | grep "^${pane_id}" | awk '{print $2}')

  if [[ -z "$pid" ]]; then
    echo "unknown"
    return
  fi

  # Check process tree for known agents
  local procs
  procs=$(ps -T -p "$pid" 2>/dev/null | awk 'NR>1{print $3}' | tr '\n' ' ')
  procs+=" $(ps -o command= -p "$pid" 2>/dev/null)"
  # Also check child processes
  procs+=" $(pgrep -P "$pid" 2>/dev/null | xargs -I{} ps -o command= -p {} 2>/dev/null | tr '\n' ' ')"

  case "$procs" in
    *claude*)   echo "claude"  ;;
    *opencode*) echo "opencode" ;;
    *aider*)    echo "aider"   ;;
    *codex*)    echo "codex"   ;;
    *gemini*)   echo "gemini"  ;;
    *)          echo "shell"   ;;
  esac
}

# ─── Status Detection ────────────────────────────────────────────

capture_pane() {
  local pane_id="$1"
  local lines="${2:-$CAPTURE_LINES}"
  tmux capture-pane -t "$pane_id" -p -S "-${lines}" 2>/dev/null | sed '/^$/d' | tail -n "${lines}"
}

# Analyze pane output to determine status
detect_status() {
  local pane_id="$1"
  local output
  output=$(capture_pane "$pane_id")

  if [[ -z "$output" ]]; then
    echo "empty"
    return
  fi

  local last_lines
  last_lines=$(echo "$output" | tail -20)

  # Check for errors first
  if echo "$last_lines" | grep -qiE '(error:|ERR!|failed|timeout|permission denied|traceback|exception|unhandled|FATAL)'; then
    echo "error"
    return
  fi

  # Check for busy indicators
  if echo "$last_lines" | grep -qiE '(reading|editing|writing|running|searching|executing|analyzing|compiling|building|installing|⠋|⠙|⠹|⠸|⠼|⠴|⠦|⠧|⠇|⠏|\.{3,}|\btool\b)'; then
    echo "busy"
    return
  fi

  # Check for completion
  if echo "$last_lines" | grep -qiE '(done|complete|finished|✓|✔|success|created|updated)'; then
    echo "done"
    return
  fi

  # Check for idle (prompt waiting)
  if echo "$last_lines" | tail -3 | grep -qE '(\$\s*$|>\s*$|❯\s*$|╭─|What can I help)'; then
    echo "idle"
    return
  fi

  echo "unknown"
}

# Extract a short task description from pane output
extract_task() {
  local pane_id="$1"
  local output
  output=$(capture_pane "$pane_id" 40)

  # Look for file paths being edited
  local file_ref
  file_ref=$(echo "$output" | grep -oE '(\./|\.\./|/)?[a-zA-Z0-9_/.-]+\.(ts|tsx|js|jsx|py|rs|go|rb|java|md|yaml|yml|json|toml|sql|sh)' | tail -1)

  # Look for tool calls
  local tool_ref
  tool_ref=$(echo "$output" | grep -oiE '(Read|Edit|Write|Bash|Grep|Glob|Agent)\b' | tail -1)

  # Look for error messages
  local err_ref
  err_ref=$(echo "$output" | grep -oiE 'error:.*' | tail -1 | head -c 60)

  if [[ -n "$err_ref" ]]; then
    echo "ERR: $err_ref"
  elif [[ -n "$tool_ref" && -n "$file_ref" ]]; then
    echo "${tool_ref} ${file_ref}"
  elif [[ -n "$file_ref" ]]; then
    echo "$file_ref"
  else
    echo "—"
  fi
}

# ─── Commands ────────────────────────────────────────────────────

cmd_list() {
  require_tmux
  local panes pane_id agent status task
  panes=$(get_panes)

  if [[ -z "$panes" ]]; then
    warn "no panes found"
    return
  fi

  printf '%-10s %-14s %-10s %s\n' "PANE" "AGENT" "STATUS" "TASK"
  printf '%-10s %-14s %-10s %s\n' "─────" "──────" "──────" "──────────"

  for pane_id in $panes; do
    agent=$(detect_agent "$pane_id")
    status=$(detect_status "$pane_id")
    task=$(extract_task "$pane_id")
    printf '%-10s %-14s %-10s %s\n' "$pane_id" "$agent" "$status" "$task"
  done
}

cmd_dashboard() {
  require_tmux
  local panes pane_id agent status task status_icon
  panes=$(get_panes)

  if [[ -z "$panes" ]]; then
    warn "no panes found"
    return
  fi

  local pane_count=0
  local busy_count=0
  local idle_count=0
  local error_count=0
  local rows=""

  for pane_id in $panes; do
    agent=$(detect_agent "$pane_id")
    status=$(detect_status "$pane_id")
    task=$(extract_task "$pane_id")

    case "$status" in
      busy)   status_icon="🟢 busy "; ((busy_count++)) ;;
      idle)   status_icon="🟡 idle "; ((idle_count++)) ;;
      error)  status_icon="🔴 error"; ((error_count++)) ;;
      done)   status_icon="✅ done "; ((idle_count++)) ;;
      *)      status_icon="⚪ ?    "; ((idle_count++)) ;;
    esac

    rows+=$(printf '\n│ %-8s │ %-12s │ %-9s │ %-30s │' "$pane_id" "$agent" "$status_icon" "${task:0:30}")
    ((pane_count++))
  done

  echo ""
  echo "╭──────────────────────────────────────────────────────────────╮"
  echo "│                    TMUX AGENT DASHBOARD                      │"
  echo "│   Total: $pane_count  ·  Busy: $busy_count  ·  Idle: $idle_count  ·  Errors: $error_count"
  echo "├──────────┼──────────────┼───────────┼────────────────────────────────┤"
  echo "│ PANE     │ AGENT        │ STATUS    │ TASK                           │"
  echo "├──────────┼──────────────┼───────────┼────────────────────────────────┤"
  echo -n "$rows"
  echo ""
  echo "╰──────────┴──────────────┴───────────┴────────────────────────────────╯"
  echo ""
}

cmd_detail() {
  local pane_id="${1:-}"
  if [[ -z "$pane_id" ]]; then
    err "usage: agent-status.sh detail <pane_id>"
    exit 1
  fi

  require_tmux
  local agent status
  agent=$(detect_agent "$pane_id")
  status=$(detect_status "$pane_id")

  echo ""
  echo "━━━ Pane $pane_id ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  Agent:  $agent"
  echo "  Status: $status"
  echo "━━━ Recent Output ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  capture_pane "$pane_id" "$DETAIL_LINES"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""
}

cmd_errors() {
  require_tmux
  local panes pane_id agent status task
  panes=$(get_panes)
  local found=0

  for pane_id in $panes; do
    status=$(detect_status "$pane_id")
    if [[ "$status" == "error" ]]; then
      agent=$(detect_agent "$pane_id")
      task=$(extract_task "$pane_id")
      echo "🔴 $pane_id ($agent): $task"
      found=1
    fi
  done

  if [[ $found -eq 0 ]]; then
    info "No errors detected across any pane"
  fi
}

cmd_send() {
  local pane_id="${1:-}"
  local message="${2:-}"
  if [[ -z "$pane_id" || -z "$message" ]]; then
    err "usage: agent-status.sh send <pane_id> \"<message>\""
    exit 1
  fi

  require_tmux

  # Check if target pane is idle before sending
  local status
  status=$(detect_status "$pane_id")
  if [[ "$status" == "busy" ]]; then
    warn "Pane $pane_id appears busy. Sending anyway, but the message may get interleaved."
  fi

  tmux send-keys -t "$pane_id" "$message" Enter
  info "Sent to $pane_id: ${message:0:60}..."
}

# ─── Main ────────────────────────────────────────────────────────

case "${1:-help}" in
  list)     cmd_list     ;;
  dashboard) cmd_dashboard ;;
  detail)   cmd_detail "${2:-}" ;;
  errors)   cmd_errors   ;;
  send)     cmd_send "${2:-}" "${3:-}" ;;
  help|*)
    echo "Usage: agent-status.sh <command> [args]"
    echo ""
    echo "Commands:"
    echo "  list                 List all panes with agent type and status"
    echo "  dashboard            Show formatted status dashboard"
    echo "  detail <pane_id>     Show detailed output for one pane"
    echo "  errors               Show only panes with errors"
    echo "  send <pane_id> <msg> Send a command to a pane"
    ;;
esac
