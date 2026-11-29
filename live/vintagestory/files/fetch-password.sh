#!/bin/bash
# Fetch the server password from Secret Manager into a file the container
# reads (mounted read-only at /run/secrets). Runs before every container
# start. Fails if the password can't be fetched: there's no whitelist, so
# the server must not start without one. /run is in memory, so the password
# never touches the boot disk.
set -euo pipefail

dir=/run/vintagestory/secrets
file=$dir/server-password

md() {
  curl -sSf -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/$1"
}

project=$(md project/project-id)
token=$(md instance/service-accounts/default/token | sed -E 's/.*"access_token":"([^"]+)".*/\1/')

response=$(curl -sSf -H "Authorization: Bearer $token" \
  "https://secretmanager.googleapis.com/v1/projects/$project/secrets/$PASSWORD_SECRET/versions/latest:access") || {
  echo "Can't read secret $PASSWORD_SECRET (no version added yet?)" >&2
  exit 1
}
data=$(tr -d '\n' <<<"$response" | sed -nE 's/.*"data": *"([^"]+)".*/\1/p')
[[ -n "$data" ]] || { echo "Secret $PASSWORD_SECRET has no payload" >&2; exit 1; }

# The container runs as UID 1654; only it and root may read the file.
install -d -m 0750 -o root -g 1654 "$dir"
(umask 0137 && base64 -d <<<"$data" >"$file.new")
chown root:1654 "$file.new"
mv "$file.new" "$file"
echo "Server password fetched from $PASSWORD_SECRET"
