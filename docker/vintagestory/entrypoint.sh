#!/usr/bin/env bash
# Runs the server with a named pipe as its console, so that:
#   - SIGTERM/SIGINT (e.g. `docker stop`) becomes a graceful "/stop", which
#     saves the world before exiting, instead of killing the process;
#   - admins can send console commands with `vs-console "<command>"`.
set -euo pipefail

# Until the server is running, a stop just gets remembered. Without a
# handler, bash as PID 1 would ignore SIGTERM and the container would wait
# out the whole stop timeout.
stop_requested=0
trap 'stop_requested=1' TERM INT

console=/run/vs/console
rm -f "$console"
mkfifo "$console"

# Start marker for vs-healthcheck: only logs newer than this count as "ready".
touch /run/vs/started

# A new world is created from world.json (world height, worldgen settings).
# --setconfig merges those values into serverconfig.json and exits; the
# world itself is generated on the start below. Existing worlds are never
# touched: these settings mostly can't change after creation anyway.
# Two quirks, both found by testing 1.22.7: the JSON must be on one line
# (multi-line input crashes with a NullReferenceException), and a successful
# --setconfig exits with status 200.
if [[ ! -e /data/Saves/default.vcdbs ]]; then
  echo "No world yet: applying /opt/vintagestory-config/world.json"
  rc=0
  dotnet /opt/vintagestory/VintagestoryServer.dll --dataPath /data \
    --setconfig="$(tr -d '\n' </opt/vintagestory-config/world.json)" || rc=$?
  if [[ $rc -ne 0 && $rc -ne 200 ]]; then
    echo "applying world.json failed (exit $rc)" >&2
    exit "$rc"
  fi
fi

if ((stop_requested)); then
  echo "Stop requested before the server started"
  exit 0
fi

# Hold the pipe open read-write so the server never sees EOF on stdin when a
# vs-console writer disconnects.
exec 3<>"$console"

dotnet /opt/vintagestory/VintagestoryServer.dll --dataPath /data \
  --addModPath /opt/vintagestory-mods "$@" <&3 &
pid=$!

trap 'echo "/stop" >&3' TERM INT
# A stop that arrived while the server was launching: pass it on now. The
# console pipe buffers it until the server reads it.
if ((stop_requested)); then echo "/stop" >&3; fi

# `wait` returns early when a trapped signal arrives, so keep waiting until
# the server process has actually exited, then pass its exit status through.
status=0
while true; do
  if wait "$pid"; then status=0; else status=$?; fi
  kill -0 "$pid" 2>/dev/null || break
done
exit "$status"
