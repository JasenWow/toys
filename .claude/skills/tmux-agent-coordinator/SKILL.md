---
name: tmux-agent-coordinator
description: >
  Coordinate multiple AI coding agents (Claude Code, OpenCode, Aider, etc.) running in tmux panes.
  Use when the user asks about other agents' status, wants to check what's running in other panes,
  needs to dispatch tasks to specific agents, wants a dashboard of all agents, or mentions "agent status",
  "other agents", "tmux agents", "who's working on what", "check other panes", "coordinate agents",
  "dispatch to agent", or any question about the status of parallel work happening across tmux.
---

# Tmux Agent Coordinator

Manage and monitor multiple AI coding agents running in tmux panes. This skill lets you see what every agent is doing, coordinate work between them, and detect issues — all by reading their console output.

## How It Works

Every agent writes its activity to the tmux pane it's running in. By capturing pane content with `tmux capture-pane`, we can parse each agent's status from its recent output. No extra infrastructure needed — just tmux.

## Quick Reference

| What | Command |
|------|---------|
| List all panes with agents | `scripts/agent-status.sh list` |
| Show status dashboard | `scripts/agent-status.sh dashboard` |
| Get one pane's detail | `scripts/agent-status.sh detail <pane_id>` |
| Watch for errors | `scripts/agent-status.sh errors` |
| Send command to a pane | `scripts/agent-status.sh send <pane_id> "<command>"` |
| Monitor all panes continuously | `scripts/agent-monitor.sh` |

## Agent Detection

Agents are identified by the running process in each pane. The script checks `pane_current_command` and the actual process tree to detect:

- **Claude Code** — process `claude` or `node` with claude in args
- **OpenCode** — process `opencode`
- **Aider** — process `aider`
- **Generic** — any pane with a running REPL or interactive session

Panes running only a shell (`zsh`, `bash`, `fish`) without an active agent process are marked as idle.

## Status Parsing

The script reads the last 80 lines of each pane and looks for patterns:

**Busy indicators** (agent is working):
- Tool calls: `Read`, `Edit`, `Write`, `Bash`, `Grep`, etc.
- Progress: spinner characters, percentage bars, "Running...", "Searching..."
- File operations: file paths being opened or modified

**Idle indicators** (agent is waiting):
- Prompt character with cursor blinking
- "What can I help you with?" or similar idle message
- Empty output after the last response

**Error indicators** (agent needs attention):
- `Error:`, `error:`, `ERR!`, `failed`, `timeout`
- Permission denied messages
- Stack traces

**Done indicators** (agent completed a task):
- "Done", "Complete", "finished", "✓"
- No active tool calls in recent output

## Usage Patterns

### 1. Check All Agents' Status

Run `scripts/agent-status.sh dashboard` to get a summary:

```
╭──────────────────────────────────────────────────╮
│           TMUX AGENT DASHBOARD                    │
├──────────┬──────────────┬──────────┬─────────────┤
│ PANE     │ AGENT        │ STATUS   │ TASK        │
├──────────┼──────────────┼──────────┼─────────────┤
│ %0       │ claude       │ 🟢 busy  │ Editing foo │
│ %1       │ opencode     │ 🟡 idle  │ —           │
│ %3       │ claude       │ 🔴 error │ npm install │
│ %5       │ aider        │ 🟢 busy  │ Refactoring │
╰──────────┴──────────────┴──────────┴─────────────╯
```

If no pane IDs are known yet, first run `scripts/agent-status.sh list` to discover them.

### 2. Get Detailed Status of One Agent

Run `scripts/agent-status.sh detail <pane_id>` to see the last 30 lines of a specific pane's output with status analysis. Use this when the dashboard shows an error or you want to understand exactly what an agent is doing.

### 3. Coordinate Work Between Agents

To dispatch a task to a specific agent:

```bash
scripts/agent-status.sh send %1 "Please refactor the authentication module in src/auth.ts"
```

The script sends the text as if typed into that pane. The agent will pick it up as a new user message.

**Best practices for dispatching:**
- Always check the agent is idle before sending (`dashboard` first)
- Be specific — write the full task as you would type it yourself
- Don't send to agents showing errors — investigate the error first
- For long tasks, consider writing instructions to a file and asking the agent to read it

### 4. Monitor for Issues

Run `scripts/agent-status.sh errors` to scan all panes for error patterns. Returns only panes with detected errors.

For continuous monitoring, use `scripts/agent-monitor.sh` which checks all panes every 30 seconds and reports status changes.

### 5. Summarize Work Across Agents

When the user asks "what's everyone working on" or "summarize progress":

1. Run `scripts/agent-status.sh dashboard` to get the overview
2. For any pane showing `busy`, run `scripts/agent-status.sh detail <pane_id>` to get specifics
3. Synthesize a summary of who is doing what and how far along they are

## Task Distribution Strategy

When the user asks to distribute work across agents:

1. **Survey**: Run the dashboard to find idle agents
2. **Partition**: Break the task into independent subtasks (no file conflicts)
3. **Assign**: Send each subtask to an idle agent via `send`
4. **Verify**: After sending, wait 5 seconds and re-check dashboard to confirm they started

**Conflict avoidance rules:**
- No two agents should edit the same file simultaneously
- If agents need to edit nearby files in the same module, run them sequentially
- Database migrations and schema changes should run on a single agent
- Tests that depend on file state should wait for file edits to complete

## Limitations

- Pane content is a fixed-size buffer (typically 10000 lines). Very old output scrolls off.
- Agent detection relies on process names — custom wrappers or renamed binaries won't be detected.
- `send` types text directly into the pane. If the agent is mid-response, the text may get interleaved. Always check idle status first.
- tmux sessions must be on the same server — this doesn't work across SSH to different hosts (though it works within a shared tmux session).

## Prerequisites

- tmux must be running
- The current Claude Code session must be inside a tmux pane (or have access to the tmux server)
- `ps` command available for process inspection
