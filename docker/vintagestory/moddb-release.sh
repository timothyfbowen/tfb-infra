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
# Resolve to a numeric mod id through the full list, where each field means
# one thing. /api/mod/<x> alone is ambiguous: it also matches other mods'
# mod id strings, so "bedspawn" returned "OPets.de bedspawn" rather than the
# mod at mods.vintagestory.at/bedspawn, and a number from a /show/mod/<n>
# link is an asset id, which can equal some other mod's id.
lookup() {
  jq -r --arg a "$1" --arg f "$2" '.mods[] | select((.[$f] | tostring) == $a) | .modid' <<<"$all" | head -1
}
all=$(curl -sSf "$api/mods")
if [[ "$mod" =~ ^[0-9]+$ ]]; then
  id=$(lookup "$mod" assetid)
  id=${id:-$mod} # else a mod id
else
  id=$(lookup "$mod" urlalias)
  id=${id:-$mod} # else let the API try (e.g. a mod id string)
fi
info=$(curl -sS "$api/mod/$id")
[[ $(jq -r '.statuscode' <<<"$info" 2>/dev/null) == "200" ]] || { echo "ModDB has no mod '$mod'" >&2; exit 1; }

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
