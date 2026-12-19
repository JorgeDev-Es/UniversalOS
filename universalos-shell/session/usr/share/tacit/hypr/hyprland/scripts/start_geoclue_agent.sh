#!/usr/bin/env bash

# List of known possible GeoClue agent paths
AGENT_PATHS=(
  /usr/libexec/geoclue-2.0/demos/agent
  /usr/lib/geoclue-2.0/demos/agent
  "$HOME/.nix-profile/libexec/geoclue-2.0/demos/agent"
  "$HOME/.nix-profile/lib/geoclue-2.0/demos/agent"
  /run/current-system/sw/libexec/geoclue-2.0/demos/agent
)

# Find the first valid agent path before scanning /proc with pgrep
agent=""
for path in "${AGENT_PATHS[@]}"; do
    if [ -x "$path" ]; then
        agent="$path"
        break
    fi
done

if [ -z "$agent" ]; then
    exit 0
fi

# Check if GeoClue agent is already running
if pgrep -f 'geoclue-2.0/demos/agent' > /dev/null; then
    exit 0
fi

exec "$agent"
