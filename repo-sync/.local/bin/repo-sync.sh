#!/bin/bash
# Fetches every git repo in the folders below and fast-forwards the ones that are clean.
# A repo with uncommitted changes, or whose branch cannot fast-forward, is fetched and left as it is.

export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin"
# Never wait on a prompt: an unreachable or unauthenticated remote fails instead of hanging the run.
export GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=15"

LOG="$HOME/Library/Logs/repo-sync.log"

# A folder that is itself a repo is updated; so is every repo directly inside a folder ending in /*.
# Paths from every machine go here: one that does not exist on this machine is passed over silently.
TARGETS=(
  "$HOME/Projects/personal/*"
  "$HOME/Projects/touchtunes/soundwave-workspace"
  "$HOME/Projects/touchtunes/soundwave-workspace/repos/*"
)

updated=0; current=0; skipped=0; failed=0

sync_repo() {
  local dir="$1" name branch before after
  name="${dir/#$HOME\//}"
  branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)"

  if ! git -C "$dir" fetch --prune --quiet 2>/dev/null; then
    echo "FAIL     $name (fetch)"; failed=$((failed + 1)); return
  fi
  if ! git -C "$dir" diff --quiet || ! git -C "$dir" diff --cached --quiet; then
    echo "SKIP     $name ($branch, local changes)"; skipped=$((skipped + 1)); return
  fi
  if ! git -C "$dir" rev-parse --abbrev-ref '@{upstream}' >/dev/null 2>&1; then
    echo "SKIP     $name ($branch, no upstream)"; skipped=$((skipped + 1)); return
  fi

  before="$(git -C "$dir" rev-parse HEAD)"
  if ! git -C "$dir" merge --ff-only --quiet '@{upstream}' 2>/dev/null; then
    echo "SKIP     $name ($branch, cannot fast-forward)"; skipped=$((skipped + 1)); return
  fi
  after="$(git -C "$dir" rev-parse HEAD)"
  if [ "$before" = "$after" ]; then
    current=$((current + 1))
  else
    echo "UPDATED  $name ($branch, $(git -C "$dir" rev-list --count "$before..$after") commits)"
    updated=$((updated + 1))
  fi
}

mkdir -p "$(dirname "$LOG")"
exec >>"$LOG" 2>&1
echo "== $(date '+%Y-%m-%d %H:%M') =="

for target in "${TARGETS[@]}"; do
  # unquoted on purpose so a trailing /* expands
  for dir in $target; do
    [ -e "$dir/.git" ] && sync_repo "$dir"
  done
done

echo "updated=$updated up-to-date=$current skipped=$skipped failed=$failed"
