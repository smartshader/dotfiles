[[ "$OS" != "Darwin" ]] && return 0

_repo_sync_label="com.imad.repo-sync"
_repo_sync_domain="gui/$(id -u)"

# reload so a changed schedule takes effect; the job itself only runs at its scheduled time
launchctl bootout "$_repo_sync_domain/$_repo_sync_label" &>/dev/null || true
launchctl bootstrap "$_repo_sync_domain" "$HOME/Library/LaunchAgents/$_repo_sync_label.plist"
