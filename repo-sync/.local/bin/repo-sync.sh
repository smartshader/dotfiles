#!/bin/bash
# Fetches every git repo in the folders below and fast-forwards the ones that are clean.
# A repo with uncommitted changes, or whose branch cannot fast-forward, is fetched and left as it is.

export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin"
# Never wait on a prompt: an unreachable or unauthenticated remote fails instead of hanging the run.
export GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=15"

LOG="$HOME/Library/Logs/repo-sync.log"

# Every repo found anywhere under these folders is updated, including repos nested inside other repos.
# Linked git worktrees are left alone: the agent working in each one manages it.
# Paths from every machine go here: one that does not exist on this machine is passed over silently.
ROOTS=(
  "$HOME/Projects/personal"
  "$HOME/Projects/platform"
  "$HOME/Projects/touchtunes"
)

# Directories never searched for repos: dependency, build and cache output.
PRUNE=(node_modules .venv venv vendor target dist build .terraform .cache)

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

prune_expr=()
for name in "${PRUNE[@]}"; do
  prune_expr+=(${prune_expr[@]:+-o} -name "$name")
done

is_worktree() {
  local git_dir common_dir
  git_dir="$(cd "$1" && git rev-parse --path-format=absolute --git-dir 2>/dev/null)"
  common_dir="$(cd "$1" && git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  [ -n "$git_dir" ] && [ "$git_dir" != "$common_dir" ]
}

for root in "${ROOTS[@]}"; do
  [ -d "$root" ] || continue
  worktree=""
  # Process substitution keeps the loop in this shell so sync_repo's counters survive.
  # C-locale sort lists a worktree before anything nested inside it.
  while IFS= read -r gitpath; do
    dir="$(dirname "$gitpath")"
    # Linked worktrees, and anything nested in them, belong to the agent working there.
    [ -n "$worktree" ] && [[ "$dir/" == "$worktree/"* ]] && continue
    if is_worktree "$dir"; then
      worktree="$dir"; continue
    fi
    sync_repo "$dir"
  done < <(find "$root" -type d \( "${prune_expr[@]}" \) -prune -o -name .git -prune -print 2>/dev/null | LC_ALL=C sort)
done

echo "updated=$updated up-to-date=$current skipped=$skipped failed=$failed"
