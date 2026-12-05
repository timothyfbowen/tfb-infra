#!/usr/bin/env bash
# Boot the image on an empty data volume, as a brand-new world, and check:
#   - the server becomes healthy (world generated, accepting players);
#   - every mod in the image loaded;
#   - world.json's settings made it into serverconfig.json, and the running
#     world uses them (over the play style preset);
#   - server.json and the server password are applied, the password never
#     shows up in the logs, and without a password the server won't start;
#   - a docker stop saves the world and shuts down cleanly.
#   - the log has no errors, except known ones accepted in known_errors.
#
#   docker/vintagestory/smoke-test.sh <image> [timeout-seconds]
#
# Needs docker, jq and unzip.
set -euo pipefail

world_json="$(dirname "$0")/world.json"
server_json="$(dirname "$0")/server.json"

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

# The game prints booleans as True/False; everything else must match exactly.
normalize() {
  case "$1" in
    True | true) echo true ;;
    False | false) echo false ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# What to check, read up front so a broken or restructured world.json fails
# here (jq -e, set -e) instead of silently checking nothing later.
leaf_pairs='paths(scalars) as $p | [($p | join(".")), (getpath($p) | tojson)] | @tsv'
config_pairs=$(jq -er "$leaf_pairs" "$world_json" "$server_json")
world_pairs=$(jq -er '.WorldConfig.WorldConfiguration | to_entries[] | [.key, .value] | @tsv' "$world_json")
[[ -n "$config_pairs" && -n "$world_pairs" ]] || fail "nothing to check in $world_json"

tmp=$(mktemp -d)

# Without a password the image must refuse to start (there's no whitelist).
if docker run --rm --platform linux/amd64 "$image" >"$tmp/nopw.log" 2>&1; then
  fail "started without a server password"
fi
grep -q "refusing to start an open server" "$tmp/nopw.log" || fail "no-password start failed for another reason: $(tail -3 "$tmp/nopw.log")"
echo "No password: refused to start"

# A test password with characters that need JSON escaping.
password="smoke-$$-\"quote\\back"
printf '%s' "$password" >"$tmp/server-password"
chmod 0644 "$tmp/server-password"

docker volume create "$volume" >/dev/null
docker run -d --name "$name" --platform linux/amd64 -v "$volume:/data" \
  --mount "type=bind,src=$tmp/server-password,dst=/run/secrets/server-password,readonly" \
  "$image" >/dev/null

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

# Every leaf value in world.json must be in serverconfig.json at the same
# path, as the game stored it.
config=$(docker exec "$name" cat /data/serverconfig.json)
while IFS=$'\t' read -r key want; do
  got=$(jq -c --arg k "$key" 'getpath($k | split("."))' <<<"$config")
  [[ "$got" == "$want" ]] || fail "serverconfig.json $key is $got, world.json says $want"
  echo "Config: $key = $got"
done <<<"$config_pairs"

# And the world must actually use them: a play style preset sets some of
# the same keys, and ours have to win. Ask the running world.
# Only output since each query counts, and the key must match exactly (the
# answer reads "] <key> currently has value: <value>").
checked=0
while IFS=$'\t' read -r key want; do
  since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  docker exec "$name" vs-console "/worldconfig $key"
  got=""
  for _ in 1 2 3 4 5; do
    sleep 1
    got=$(docker logs --since "$since" "$name" 2>&1 | grep -F "] $key currently has value: " |
      tail -1 | sed 's/.*currently has value: //' | tr -d '\r' || true)
    [[ -n "$got" ]] && break
  done
  [[ "$(normalize "$got")" == "$(normalize "$want")" ]] ||
    fail "world uses $key = ${got:-<no answer>}, world.json says $want"
  echo "World: $key = $got"
  checked=$((checked + 1))
done <<<"$world_pairs"
((checked > 0)) || fail "no world settings were checked"

got=$(jq -r .Password <<<"$config")
[[ "$got" == "$password" ]] || fail "serverconfig.json Password is not the test password"
echo "Config: Password set"
# Capture first: with pipefail, `docker logs | grep -q` can't be trusted to
# report a match.
container_log=$(docker logs "$name" 2>&1)
if grep -qF "$password" <<<"$container_log"; then
  fail "the server password appears in the container log"
fi

# Errors anywhere in this run's log, including from the queries above,
# except known ones accepted on purpose (extended regexes, as narrow as
# possible). The game skips a patch that fails; it never stops the server.
known_errors=(
  # Firepits Show Fuel 2.0.2: its fuel texture patches add to the firepit's
  # texturesByType, which its own aa-firepit.json patch creates, and the game
  # doesn't always apply that one first (which fuels fail varies by setup;
  # reported on its ModDB page). The fuel shows its default look instead.
  'in firepitsshowfuel:patches/patch-[a-z-]+\.json failed because supplied path /texturesByType/'
  # Aldi's Classes 2.4.5: one crop drop bonus doesn't match 1.22.7's
  # pineapple; the class just gets no bonus on pineapple.
  'in aldiclasses:patches/cropsdroprate/survival-blocktypes-plant-crop-pineapple\.json failed because supplied path /dropsByType/'
)
log=$(docker exec "$name" cat /data/Logs/server-main.log)
errors=$(grep -F '[Error]' <<<"$log" || true)
for known in "${known_errors[@]}"; do
  errors=$(grep -vE "$known" <<<"$errors" || true)
done
accepted=$(grep -cF '[Error]' <<<"$log" || true)
echo "Known errors accepted: $((accepted - $(grep -cF '[Error]' <<<"$errors" || true)))"
if [[ -n "$errors" ]]; then
  echo "$errors"
  fail "errors in server-main.log"
fi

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
