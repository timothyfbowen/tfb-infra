#!/usr/bin/env bash
# Print the Dockerfile ADD line for a ModDB mod release, plus what to check
# before adding it. Nothing is changed; paste the line into the Dockerfile's
# mods stage yourself.
#
#   docker/vintagestory/moddb-release.sh betterruins          # newest stable release for our game version
#   docker/vintagestory/moddb-release.sh terraprety 7.11.1    # a given version
#
# The argument is the mod's URL alias (mods.vintagestory.at/<alias>), its
# numeric mod id, or the number in a mods.vintagestory.at/show/mod/<n> link
# (an asset id). Needs curl, jq and shasum.
set -euo pipefail

mod=${1:?usage: moddb-release.sh <alias-or-id> [version]}
want=${2:-}

game_version=$(sed -n 's/^ARG VS_VERSION=//p' "$(dirname "$0")/Dockerfile" | head -1)

api=https://mods.vintagestory.at/api
# /api/mod/<x> takes a mod id or most URL aliases. A number from a
# /show/mod/<n> link is an asset id, which can equal some other mod's id, so
# numbers are looked up as asset ids first; aliases the API doesn't resolve
# (e.g. algernonswatersheds) are looked up in the full list too.
lookup() {
  curl -sSf "$api/mods" | jq -r --arg a "$1" --arg f "$2" '.mods[] | select((.[$f] | tostring) == $a) | .modid' | head -1
}
id=""
[[ "$mod" =~ ^[0-9]+$ ]] && id=$(lookup "$mod" assetid)
info=$(curl -sS "$api/mod/${id:-$mod}")
if [[ $(jq -r '.statuscode' <<<"$info" 2>/dev/null) != "200" ]]; then
  id=$(lookup "$mod" urlalias)
  [[ -n "$id" ]] || { echo "ModDB has no mod '$mod'" >&2; exit 1; }
  info=$(curl -sSf "$api/mod/$id")
fi

if [[ -n "$want" ]]; then
  release=$(jq -e --arg v "$want" '.mod.releases[] | select(.modversion == $v)' <<<"$info") \
    || { echo "no release $want of $mod" >&2; exit 1; }
else
  # Newest stable release tagged for our game version: the newest overall
  # may be for the next game version, or a pre-release (-pre, -rc).
  release=$(jq -e --arg g "$game_version" '[.mod.releases[] | select((.tags | index($g)) and (.modversion | test("-") | not))][0]' <<<"$info") \
    || { echo "no release of $mod is tagged for $game_version; pass a version to override" >&2; exit 1; }
fi

name=$(jq -r '.mod.name' <<<"$info")
version=$(jq -r '.modversion' <<<"$release")
url=$(jq -r '.mainfile' <<<"$release")
file=$(jq -r '.filename' <<<"$release")
tags=$(jq -r '.tags | join(", ")' <<<"$release")

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -sSfL -o "$tmp/mod.zip" "$url"
sha=$(shasum -a 256 "$tmp/mod.zip" | cut -d' ' -f1)
modinfo=$(unzip -p "$tmp/mod.zip" modinfo.json 2>/dev/null || echo '{}')

page=https://mods.vintagestory.at/$mod
[[ "$mod" =~ ^[0-9]+$ ]] && page=https://mods.vintagestory.at/show/mod/$mod
echo "# $name $version: $page"
echo "ADD --chmod=0644 --checksum=sha256:$sha \\"
echo "    \"$url\" \\"
echo "    /opt/vintagestory-mods/$file"
echo
echo "Tested game versions: $tags"
[[ ",$(jq -r '.tags | join(",")' <<<"$release")," == *",$game_version,"* ]] \
  || echo "WARNING: not tagged for our game version ($game_version)"
# modinfo keys are case-insensitive in the game; check the common spellings.
# Players need it unless requiredOnClient is false or side is server. Unset
# means true. (jq's // can't be used here: it treats false as missing.)
if [[ $(jq -r '([.requiredOnClient, .RequiredOnClient] | any(. == false)) or ([.side, .Side] | any(ascii_downcase? == "server"))' <<<"$modinfo" 2>/dev/null) != "true" ]]; then
  echo "Players need it too: after deploying, run client-mods-bundle.sh --upload"
fi
echo "modinfo: $(jq -c '{modid: (.modid // .ModID), side: (.side // .Side), requiredOnClient, dependencies: (.dependencies // .Dependencies)}' <<<"$modinfo" 2>/dev/null || echo 'unreadable (may be JSON5)')"
