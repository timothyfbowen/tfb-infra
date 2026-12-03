#!/usr/bin/env bash
# Build a zip of the mods players need, exactly as pinned in the Dockerfile,
# for players to install by hand (the game's automatic mod download crashed
# for the first player). Each mod is downloaded from its pinned URL and
# checked against its pinned SHA-256; server-only mods (modinfo side
# "server" or requiredOnClient false) are left out.
#
#   docker/vintagestory/client-mods-bundle.sh [--upload] [output.zip]
#
# Next to the zip it writes client-mods.json, the manifest the site's gamers
# panel lists (game version, the zip's size and SHA-256, and each mod's name,
# version and ModDB page). --upload then copies both to the bundle bucket
# (live/tfblog), with your own gcloud login: the site's tfblog-run can only
# read it. The zip goes first, so the panel never lists a bundle that isn't
# there yet. Players download it from the panel; the bucket stays private.
#
# It redistributes other people's mods: share it only with players.
# Needs curl, shasum, unzip, zip and jq, and gcloud for --upload.
set -euo pipefail

# live/tfblog's google_storage_bucket.client_mods. Neutral on purpose: the
# name is in the signed download URL players see.
bucket=${MODS_BUCKET:-vs-client-mods-178ade}
prefix=vintagestory # the object names tfblog reads

upload=false
if [[ "${1:-}" == "--upload" ]]; then
  upload=true
  shift
fi

here=$(cd "$(dirname "$0")" && pwd)
out=$(cd "$(dirname "${1:-vintagestory-client-mods.zip}")" && pwd)/$(basename "${1:-vintagestory-client-mods.zip}")
manifest=$(dirname "$out")/client-mods.json
for f in "$out" "$manifest"; do
  [[ -e "$f" ]] && { echo "$f already exists" >&2; exit 1; }
done

game_version=$(sed -n 's/^ARG VS_VERSION=//p' "$here/Dockerfile" | head -1)
[[ -n "$game_version" ]] || { echo "no VS_VERSION in the Dockerfile" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dir=$tmp/vintagestory-client-mods
mkdir "$dir"

# "<sha256> <url> <file>" for every mod in the Dockerfile's mods stage.
mods=$(tr -d '\\' <"$here/Dockerfile" | tr -s ' \n' ' ' |
  grep -oE 'ADD --chmod=0644 --checksum=sha256:[0-9a-f]+ "[^"]+" /opt/vintagestory-mods/[^ ]+' |
  sed -E 's#.*sha256:([0-9a-f]+) "([^"]+)" /opt/vintagestory-mods/(.*)#\1 \2 \3#')
[[ -n "$mods" ]] || { echo "no mods found in the Dockerfile" >&2; exit 1; }

# "<file> <page>": each mod's ModDB page, from the "# <name> <version>: <url>"
# comment moddb-release.sh writes above its ADD.
pages=$(awk '/^# .*: https:\/\// { page = $NF }
  /^[[:space:]]*\/opt\/vintagestory-mods\// { sub(/.*\/opt\/vintagestory-mods\//, ""); print $1, page; page = "" }' \
  "$here/Dockerfile")

count=0
: >"$tmp/mods.jsonl"
: >"$tmp/order"
while read -r sha url file; do
  curl -sSfL -o "$tmp/$file" "$url"
  [[ $(shasum -a 256 "$tmp/$file" | cut -d' ' -f1) == "$sha" ]] || { echo "checksum mismatch: $file" >&2; exit 1; }
  modinfo=$(unzip -p "$tmp/$file" modinfo.json 2>/dev/null || echo '{}')
  server_only=$(jq -r '([.requiredOnClient, .RequiredOnClient] | any(. == false)) or ([.side, .Side] | any(ascii_downcase? == "server"))' <<<"$modinfo" 2>/dev/null || echo false)
  if [[ "$server_only" == "true" ]]; then
    echo "skip (server only): $file"
    continue
  fi

  # The panel shows these, so a mod without them fails the build rather
  # than listing blanks. The site drops any link not on the ModDB.
  page=$(awk -v f="$file" '$1 == f { print $2 }' <<<"$pages")
  if [[ ! "$page" =~ ^https://mods\.vintagestory\.at/[^[:space:]]+$ ]]; then
    echo "warning: no ModDB page for $file; listed without a link" >&2
    page=""
  fi
  jq -ce --arg url "$page" '
    {name: (.name // .Name), version: (.version // .Version)}
    | if (.name | type) == "string" and (.version | type) == "string" then . else error("no name or version") end
    | if $url == "" then . else . + {url: $url} end' <<<"$modinfo" >>"$tmp/mods.jsonl" ||
    { echo "unreadable modinfo.json name or version: $file" >&2; exit 1; }

  mv "$tmp/$file" "$dir/"
  echo "vintagestory-client-mods/$file" >>"$tmp/order"
  echo "added: $file"
  count=$((count + 1))
done <<<"$mods"

cat >"$dir/README.txt" <<EOF
Mods for the tfb Vintage Story server (play.timothyfbowen.com)
Game version: $game_version

Install:
1. Close Vintage Story.
2. Copy the $count .zip files in this folder, WITHOUT unzipping them, into your
   game's Mods folder:
     Windows: %appdata%\\VintagestoryData\\Mods
     macOS:   ~/Library/Application Support/VintagestoryData/Mods
     Linux:   ~/.config/VintagestoryData/Mods
   (In the game, Mod Manager has a button that opens this folder.)
3. If the Mods folder already has another version of any of these mods,
   delete the old one.
4. Start the game, then Multiplayer > Add server > play.timothyfbowen.com
   and enter the server password when asked.

These are the exact versions the server runs. A different version of any
of them can stop you from joining.
EOF

# Added by name, so the zip lists the mods in the manifest's order (the
# Dockerfile's); zip -r would use the directory's, which varies.
echo vintagestory-client-mods/README.txt >>"$tmp/order"
(cd "$tmp" && zip -q -X "$out" -@ <order)

jq -s --arg game_version "$game_version" \
  --argjson bytes "$(wc -c <"$out" | tr -d ' ')" \
  --arg sha256 "$(shasum -a 256 "$out" | cut -d' ' -f1)" \
  '{game_version: $game_version, bundle: {bytes: $bytes, sha256: $sha256}, mods: .}' \
  "$tmp/mods.jsonl" >"$manifest"
echo "Wrote $out ($count mods) and $manifest"

if [[ "$upload" == "true" ]]; then
  gcloud storage cp --content-type=application/zip "$out" "gs://$bucket/$prefix/vintagestory-client-mods.zip"
  gcloud storage cp --content-type=application/json "$manifest" "gs://$bucket/$prefix/client-mods.json"
  echo "Uploaded to gs://$bucket/$prefix/; the gamers panel shows it within about 5 minutes."
fi
