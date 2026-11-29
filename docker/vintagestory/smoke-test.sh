#!/usr/bin/env bash
# Boot the image on an empty data volume, as a brand-new world, and check:
#   - the server becomes healthy (world generated, accepting players);
#   - every mod in the image loaded;
#   - world.json's settings made it into serverconfig.json, and the running
#     world uses them (over the play style preset);
#   - a docker stop saves the world and shuts down cleanly.
#
#   docker/vintagestory/smoke-test.sh <image> [timeout-seconds]
#
# Needs docker, jq and unzip.
set -euo pipefail

world_json="$(dirname "$0")/world.json"

image=${1:?usage: smoke-test.sh <image> [timeout-seconds]}
timeout=${2:-900}
name=vs-smoke-$$
volume=$name-data

cleanup() {
  docker rm -f "$name" >/dev/null 2>&1 || true
  docker volume rm "$volume" >/dev/null 2>&1 || true
}
# Only a run that reaches PASS succeeds. Checking $? isn't enough: bash 3.2
# (macOS) reports 0 to an EXIT trap after some fatal errors, so a crash
# would look like a pass.
passed=0
finish() {
  local rc=$?
  cleanup
  [[ -n "${tmp:-}" ]] && rm -rf "$tmp"
  ((passed)) || ((rc)) || rc=1
  exit "$rc"
}
trap finish EXIT

fail() {
  echo "FAIL: $*" >&2
  docker logs --tail 80 "$name" >&2 || true
  exit 1
}

docker volume create "$volume" >/dev/null
docker run -d --name "$name" --platform linux/amd64 -v "$volume:/data" "$image" >/dev/null

echo "Waiting up to ${timeout}s for the server to become healthy..."
start=$SECONDS
while true; do
  status=$(docker inspect -f '{{.State.Status}} {{.State.Health.Status}}' "$name")
  [[ "$status" == "running healthy" ]] && break
  [[ "$status" == running* ]] || fail "container is $status"
  ((SECONDS - start < timeout)) || fail "not healthy after ${timeout}s ($status)"
  sleep 10
done
echo "Healthy after $((SECONDS - start))s"

# Each mod in the image must be in the game's list of loaded mods
# ("Mods, sorted by dependency: game, betterruins, ..."); a mod that fails to
# load is logged as an [Error] and left out of it. The image has no unzip, so
# read the modinfo files here.
tmp=$(mktemp -d)
docker cp -q "$name:/opt/vintagestory-mods" "$tmp/"
log=$(docker exec "$name" cat /data/Logs/server-main.log)
loaded=$(grep -m1 -o 'Mods, sorted by dependency: .*' <<<"$log") || fail "no list of loaded mods in the log"
echo "$loaded"
for zip in "$tmp"/vintagestory-mods/*.zip; do
  # Code-only mods may have no modinfo.json, and modinfo may be JSON5
  # (unquoted keys), so match loosely and fail with a reason, not set -e.
  modid=$( (unzip -p "$zip" modinfo.json 2>/dev/null || true) |
    grep -ioE '"?modid"?[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 |
    sed -E 's/.*"([^"]+)"$/\1/' || true)
  [[ -n "$modid" ]] || fail "can't read a modid from $(basename "$zip") (no root modinfo.json?)"
  grep -qiE "[:,] $modid(,|$)" <<<"$loaded" || fail "mod $modid did not load"
  echo "Mod loaded: $modid"
done
if grep -F '[Error]' <<<"$log"; then
  fail "errors in server-main.log"
fi

# Every leaf value in world.json must be in serverconfig.json at the same
# path, as the game stored it.
config=$(docker exec "$name" cat /data/serverconfig.json)
while IFS=$'\t' read -r key want; do
  got=$(jq -c --arg k "$key" 'getpath($k | split("."))' <<<"$config")
  [[ "$got" == "$want" ]] || fail "serverconfig.json $key is $got, world.json says $want"
  echo "Config: $key = $got"
done < <(jq -r 'paths(scalars) as $p | [($p | join(".")), (getpath($p) | tojson)] | @tsv' "$world_json")

# And the world must actually use them: a play style preset sets some of
# the same keys, and ours have to win. Ask the running world.
while IFS=$'\t' read -r key want; do
  docker exec "$name" vs-console "/worldconfig $key"
  got=""
  for _ in 1 2 3 4 5; do
    sleep 1
    got=$(docker logs "$name" 2>&1 | grep -o "$key currently has value: .*" | tail -1 | sed 's/.*: //' | tr -d '\r' || true)
    [[ -n "$got" ]] && break
  done
  # The game prints booleans as True/False. (tr, not ${x,,}: macOS has bash 3.2.)
  lower() { tr '[:upper:]' '[:lower:]' <<<"$1"; }
  [[ "$(lower "$got")" == "$(lower "$want")" ]] || fail "world uses $key = ${got:-<no answer>}, world.json says $want"
  echo "World: $key = $got"
done < <(jq -r '.WorldConfig.WorldConfiguration // {} | to_entries[] | [.key, .value] | @tsv' "$world_json")

echo "Stopping (graceful /stop)..."
docker stop -t 120 "$name" >/dev/null
# Capture first: `docker logs | grep -q` fails under pipefail when grep exits
# early on a match.
shutdown=$(docker logs "$name" 2>&1 | sed -n '/Handling Console Command \/stop/,$p')
[[ -n "$shutdown" ]] || fail "/stop never reached the server"
grep -q "World saved!" <<<"$shutdown" || fail "world not saved on stop"
grep -q "Stopped the server!" <<<"$shutdown" || fail "no clean shutdown in the log"
passed=1
echo "PASS"
