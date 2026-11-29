#!/bin/bash
# Graceful shutdown: on a stop, Compute Engine sets shutdown-details/stop-state
# to PENDING_STOP and waits up to the configured limit. Power off as soon as
# that happens, so the world saves right away (vintagestory.service's stop)
# and billing ends when it's done rather than at the limit.
set -uo pipefail

# Checked on a live VM during a stop: instance/attributes/shutdown-status
# (from a docs example) doesn't exist; this key does.
url="http://metadata.google.internal/computeMetadata/v1/instance/shutdown-details/stop-state"
etag=0

while true; do
  # Blocks until the value changes; a 503 just means the wait timed out.
  response=$(curl -s -i -H "Metadata-Flavor: Google" "$url?wait_for_change=true&last_etag=$etag")
  status=$(head -n 1 <<<"$response" | awk '{print $2}')
  if [[ "$status" == "200" ]]; then
    etag=$(grep -i '^etag:' <<<"$response" | awk '{print $2}' | tr -d '\r')
    if [[ $(tail -n 1 <<<"$response") == "PENDING_STOP" ]]; then
      echo "Graceful stop requested: powering off"
      systemctl poweroff
      exit 0
    fi
  elif [[ "$status" != "503" ]]; then
    sleep 5 # metadata server unavailable or key not set yet
  fi
done
