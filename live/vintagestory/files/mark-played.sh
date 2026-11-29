#!/bin/bash
# The first time a player connects this boot, tag the running image build
# played-<build> in Artifact Registry. The registry keeps played-* builds
# forever (live/prod cleanup policy): they're the rollback points for a
# world. The VM's service account may only create tags in that repository.
set -uo pipefail

port_hex=$(printf '%04X' "$GAME_PORT")

# Established TCP connections to the game port (same check as idle-stop.sh).
players() {
  awk -v port=":$port_hex" '$2 ~ port"$" && $4 == "01"' /proc/net/tcp /proc/net/tcp6 | wc -l
}

until [[ $(players) -gt 0 ]]; do sleep 60; done

md() {
  curl -sSf -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/$1"
}

# IMAGE is <location>-docker.pkg.dev/<project>/<repo>/<package>:<build>
build=${IMAGE##*:}
path=${IMAGE#*/}           # <project>/<repo>/<package>:<build>
project=${path%%/*}
repo=${path#*/}; repo=${repo%%/*}
package=${path##*/}; package=${package%:*}
location=${IMAGE%%-docker.pkg.dev/*}
parent="projects/$project/locations/$location/repositories/$repo/packages/$package"
tag="played-$build"

digest=$(docker image inspect -f '{{index .RepoDigests 0}}' "$IMAGE") || exit 1
digest=${digest#*@}

for attempt in 1 2 3 4 5; do
  token=$(md instance/service-accounts/default/token | sed -E 's/.*"access_token":"([^"]+)".*/\1/')
  code=$(curl -sS -o /dev/null -w '%{http_code}' -X POST \
    -H "Authorization: Bearer $token" -H "Content-Type: application/json" \
    -d "{\"version\": \"$parent/versions/$digest\"}" \
    "https://artifactregistry.googleapis.com/v1/$parent/tags?tagId=$tag")
  case "$code" in
    200) echo "Player connected: tagged $build as $tag"; exit 0 ;;
    409) echo "Player connected: $build already tagged $tag"; exit 0 ;;
  esac
  echo "Tagging $build failed (HTTP $code, attempt $attempt), retrying" >&2
  sleep $((attempt * 15))
done
exit 1
