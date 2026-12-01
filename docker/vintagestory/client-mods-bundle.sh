#!/usr/bin/env bash
# Build a zip of the mods players need, exactly as pinned in the Dockerfile,
# for players to install by hand (the game's automatic mod download crashed
# for the first player). Each mod is downloaded from its pinned URL and
# checked against its pinned SHA-256; server-only mods (modinfo side
# "server" or requiredOnClient false) are left out.
#
#   docker/vintagestory/client-mods-bundle.sh [output.zip]
#
# Share the result privately with players: it redistributes other people's
# mods. Needs curl, shasum, unzip, zip and jq.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
out=$(cd "$(dirname "${1:-vintagestory-client-mods.zip}")" && pwd)/$(basename "${1:-vintagestory-client-mods.zip}")
[[ -e "$out" ]] && { echo "$out already exists" >&2; exit 1; }

game_version=$(sed -n 's/^ARG VS_VERSION=//p' "$here/Dockerfile" | head -1)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dir=$tmp/vintagestory-client-mods
mkdir "$dir"

# "<sha256> <url> <file>" for every mod in the Dockerfile's mods stage.
mods=$(tr -d '\\' <"$here/Dockerfile" | tr -s ' \n' ' ' |
  grep -oE 'ADD --chmod=0644 --checksum=sha256:[0-9a-f]+ "[^"]+" /opt/vintagestory-mods/[^ ]+' |
  sed -E 's#.*sha256:([0-9a-f]+) "([^"]+)" /opt/vintagestory-mods/(.*)#\1 \2 \3#')
[[ -n "$mods" ]] || { echo "no mods found in the Dockerfile" >&2; exit 1; }

count=0
while read -r sha url file; do
  curl -sSfL -o "$tmp/$file" "$url"
  [[ $(shasum -a 256 "$tmp/$file" | cut -d' ' -f1) == "$sha" ]] || { echo "checksum mismatch: $file" >&2; exit 1; }
  modinfo=$(unzip -p "$tmp/$file" modinfo.json 2>/dev/null || echo '{}')
  server_only=$(jq -r '([.requiredOnClient, .RequiredOnClient] | any(. == false)) or ([.side, .Side] | any(ascii_downcase? == "server"))' <<<"$modinfo" 2>/dev/null || echo false)
  if [[ "$server_only" == "true" ]]; then
    echo "skip (server only): $file"
    continue
  fi
  mv "$tmp/$file" "$dir/"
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

(cd "$tmp" && zip -qr -X "$out" vintagestory-client-mods)
echo "Wrote $out ($count mods)"
