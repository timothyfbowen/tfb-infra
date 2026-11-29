#!/usr/bin/env bash
# Boot the image on an empty data volume, as a brand-new world, and check:
#   - the server becomes healthy (world generated, accepting players);
#   - every mod in the image loaded;
#   - world.json's settings made it into serverconfig.json;
#   - a docker stop saves the world and shuts down cleanly.
#
#   docker/vintagestory/smoke-test.sh <image> [timeout-seconds]
set -euo pipefail

image=${1:?usage: smoke-test.sh <image> [timeout-seconds]}
timeout=${2:-900}
name=vs-smoke-$$
volume=$name-data

cleanup() {
  docker rm -f "$name" >/dev/null 2>&1 || true
  docker volume rm "$volume" >/dev/null 2>&1 || true
}
trap cleanup EXIT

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
trap 'cleanup; rm -rf "$tmp"' EXIT
docker cp -q "$name:/opt/vintagestory-mods" "$tmp/"
log=$(docker exec "$name" cat /data/Logs/server-main.log)
loaded=$(grep -m1 -o 'Mods, sorted by dependency: .*' <<<"$log") || fail "no list of loaded mods in the log"
echo "$loaded"
for zip in "$tmp"/vintagestory-mods/*.zip; do
  modid=$(unzip -p "$zip" modinfo.json | grep -io '"modid"[^,]*' | head -1 |
    sed -E 's/.*:[[:space:]]*"([^"]+)".*/\1/')
  [[ -n "$modid" ]] || fail "no modid in $(basename "$zip")"
  grep -qiE "[:,] $modid(,|$)" <<<"$loaded" || fail "mod $modid did not load"
  echo "Mod loaded: $modid"
done
if grep -F '[Error]' <<<"$log"; then
  fail "errors in server-main.log"
fi

# world.json values, as the game stored them.
config=$(docker exec "$name" cat /data/serverconfig.json)
for want in '"MapSizeY": 448' '"landformScale": "3"' '"upheavelCommonness": "0"' '"playerMoveSpeed": "1.75"'; do
  grep -qF "$want" <<<"$config" || fail "serverconfig.json lacks $want"
  echo "Config: $want"
done

echo "Stopping (graceful /stop)..."
docker stop -t 120 "$name" >/dev/null
# Capture first: `docker logs | grep -q` fails under pipefail when grep exits
# early on a match.
shutdown=$(docker logs "$name" 2>&1 | sed -n '/Handling Console Command \/stop/,$p')
[[ -n "$shutdown" ]] || fail "/stop never reached the server"
grep -q "World saved!" <<<"$shutdown" || fail "world not saved on stop"
grep -q "Stopped the server!" <<<"$shutdown" || fail "no clean shutdown in the log"
echo "PASS"
