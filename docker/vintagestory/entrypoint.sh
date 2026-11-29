#!/usr/bin/env bash
# Runs the server with a named pipe as its console, so that:
#   - SIGTERM/SIGINT (e.g. `docker stop`) becomes a graceful "/stop", which
#     saves the world before exiting, instead of killing the process;
#   - admins can send console commands with `vs-console "<command>"`.
set -euo pipefail

console=/run/vs/console
rm -f "$console"
mkfifo "$console"

# Start marker for vs-healthcheck: only logs newer than this count as "ready".
touch /run/vs/started

# Hold the pipe open read-write so the server never sees EOF on stdin when a
# vs-console writer disconnects.
exec 3<>"$console"

dotnet /opt/vintagestory/VintagestoryServer.dll --dataPath /data "$@" <&3 &
pid=$!

trap 'echo "/stop" >&3' TERM INT

# `wait` returns early when a trapped signal arrives, so keep waiting until
# the server process has actually exited, then pass its exit status through.
status=0
while true; do
  if wait "$pid"; then status=0; else status=$?; fi
  kill -0 "$pid" 2>/dev/null || break
done
exit "$status"
