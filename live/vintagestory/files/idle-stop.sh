#!/bin/bash
# Power off after IDLE_MINUTES with no players connected. The clock starts at
# boot, so a start nobody uses also shuts down. Powering off stops
# vintagestory.service first, which saves the world.
set -euo pipefail

port_hex=$(printf '%04X' "$GAME_PORT")
limit=$((IDLE_MINUTES * 60))
idle_since=$(date +%s)

# Established TCP connections to the game port (state 01 in /proc/net/tcp*).
players() {
  awk -v port=":$port_hex" '$2 ~ port"$" && $4 == "01"' /proc/net/tcp /proc/net/tcp6 | wc -l
}

while sleep 60; do
  now=$(date +%s)
  if [[ $(players) -gt 0 ]]; then
    idle_since=$now
  elif ((now - idle_since >= limit)); then
    echo "No players for $IDLE_MINUTES minutes: powering off"
    systemctl poweroff
    exit 0
  fi
done
