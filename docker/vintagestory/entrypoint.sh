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

# The server password is required: there's no whitelist (server.json), so
# it's the only thing keeping strangers out. On the VM it comes from Secret
# Manager (live/vintagestory); never start an open server without it.
password_file=${VS_PASSWORD_FILE:-/run/secrets/server-password}
if [[ ! -s "$password_file" ]]; then
  echo "No server password at $password_file: refusing to start an open server" >&2
  exit 1
fi

# --setconfig merges JSON into serverconfig.json and exits. Two quirks, both
# found by testing 1.22.7: the JSON must be on one line (multi-line input
# crashes with a NullReferenceException), and success exits with status 200.
# It also prints every value it sets, so the password call passes "quiet".
set_config() {
  local json=$1 out=/dev/stdout rc=0
  [[ "${2:-}" == quiet ]] && out=/dev/null
  dotnet /opt/vintagestory/VintagestoryServer.dll --dataPath /data \
    --setconfig="$json" >"$out" 2>&1 || rc=$?
  if [[ $rc -ne 0 && $rc -ne 200 ]]; then
    echo "setting server config failed (exit $rc)" >&2
    exit "$rc"
  fi
}

# A new world is created from world.json (world height, worldgen settings);
# the world itself is generated on the start below. Existing worlds are
# never touched: these settings mostly can't change after creation anyway.
if [[ ! -e /data/Saves/default.vcdbs ]]; then
  echo "No world yet: applying /opt/vintagestory-config/world.json"
  set_config "$(tr -d '\n' </opt/vintagestory-config/world.json)"
fi

# Server settings (server.json) and the password are applied on every boot,
# so the repo and Secret Manager always win over edits made on the disk.
echo "Applying /opt/vintagestory-config/server.json and the server password"
set_config "$(tr -d '\n' </opt/vintagestory-config/server.json)"
password=$(<"$password_file")
password=${password//\\/\\\\}
password=${password//\"/\\\"}
set_config "{\"Password\": \"$password\"}" quiet
unset password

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
