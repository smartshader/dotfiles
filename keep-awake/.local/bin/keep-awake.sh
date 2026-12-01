#!/bin/bash
# Keeps a Mac on AC power from idle-sleeping during working hours, and outside them for as
# long as an Orca, Claude Code or Copilot CLI agent is still busy. Each pass takes a short caffeinate
# hold; when nothing calls for one the holds lapse and the Mac sleeps on its normal schedule.
# On battery it never holds.

export PATH="/usr/bin:/bin:/usr/sbin:/opt/homebrew/bin"

ORCA=/Applications/Orca.app/Contents/Resources/bin/orca
CLAUDE_SESSIONS="$HOME/.claude/projects"
# `copilot` and `gh copilot` are the same CLI and share this folder.
COPILOT_SESSIONS="$HOME/.copilot/session-state"
LOG="$HOME/Library/Logs/keep-awake.log"
CHECK_SECONDS=60
# Longer than one pass, so a gap between one agent finishing and the next starting does not let the Mac sleep.
HOLD_SECONDS=300
WORK_START_HOUR=8
WORK_END_HOUR=19
# How long an agent that is waiting (on a permission prompt, a slow tool, a reply) still counts as busy.
WAITING_MINUTES=30

on_ac_power() {
  pmset -g batt | grep -q "AC Power"
}

in_working_hours() {
  local day hour
  day=$(date +%u)
  hour=$((10#$(date +%H)))
  [ "$day" -le 5 ] && [ "$hour" -ge "$WORK_START_HOUR" ] && [ "$hour" -lt "$WORK_END_HOUR" ]
}

# Working, or in any state other than done for less than the waiting limit.
# An unreachable or missing Orca counts as no agents.
orca_agents_busy() {
  [ -x "$ORCA" ] || return 1
  "$ORCA" worktree ps --json 2>/dev/null | jq -e --argjson limit "$((WAITING_MINUTES * 60000))" '
    (now * 1000) as $now
    | [.result | (.worktrees // .items // .)[] | .agents[]?
       | select(.state == "working"
                or (.state != "done" and ($now - (.stateStartedAt // 0)) < $limit))]
    | length > 0' >/dev/null 2>&1
}

# A session whose transcript changed within the waiting limit and does not end on a finished
# turn: the model is answering, a tool is running, or a permission prompt is unanswered.
# Subagent transcripts are included, so a quiet parent with a busy subagent still counts.
claude_agents_busy() {
  local transcript
  [ -d "$CLAUDE_SESSIONS" ] || return 1
  while IFS= read -r transcript; do
    tail -n 30 "$transcript" 2>/dev/null | jq -e -s '
      map(select(.type == "user" or .type == "assistant")) | last
      | . != null
        and (.type == "user"
             or ([.message.content[]? | select(.type == "tool_use")] | length > 0))' \
      >/dev/null 2>&1 && return 0
  done < <(find "$CLAUDE_SESSIONS" -name '*.jsonl' -mmin "-$WAITING_MINUTES" 2>/dev/null)
  return 1
}

# Copilot CLI writes to its session folder while it works. Its files do not say whether a turn
# finished, so recent activity is the only signal: a session counts as busy until it has been
# quiet for the waiting limit. A machine without Copilot CLI has no folder and never counts.
copilot_agents_busy() {
  [ -d "$COPILOT_SESSIONS" ] || return 1
  [ -n "$(find "$COPILOT_SESSIONS" -type f -mmin "-$WAITING_MINUTES" 2>/dev/null | head -n 1)" ]
}

why_awake() {
  on_ac_power || return 0
  if in_working_hours; then echo "working hours"
  elif orca_agents_busy; then echo "Orca agents busy"
  elif claude_agents_busy; then echo "Claude Code agents busy"
  elif copilot_agents_busy; then echo "Copilot CLI agents busy"
  fi
}

mkdir -p "$(dirname "$LOG")"
exec >>"$LOG" 2>&1

previous="unset"
while true; do
  reason="$(why_awake)"

  if [ "$reason" != "$previous" ]; then
    if [ -n "$reason" ]; then message="keeping awake: $reason"; else message="normal sleep schedule"; fi
    echo "$(date '+%Y-%m-%d %H:%M') $message"
    previous="$reason"
  fi

  [ -n "$reason" ] && caffeinate -i -t "$HOLD_SECONDS" &
  sleep "$CHECK_SECONDS"
done
