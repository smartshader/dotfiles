[[ "$OS" != "Darwin" ]] && return 0

_keep_awake_label="com.imad.keep-awake"
_keep_awake_domain="gui/$(id -u)"

if launchctl print "$_keep_awake_domain/$_keep_awake_label" &>/dev/null; then
  # restart so a script updated by this run takes effect
  launchctl kickstart -k "$_keep_awake_domain/$_keep_awake_label"
else
  info "Starting keep-awake service..."
  launchctl bootstrap "$_keep_awake_domain" "$HOME/Library/LaunchAgents/$_keep_awake_label.plist"
fi
