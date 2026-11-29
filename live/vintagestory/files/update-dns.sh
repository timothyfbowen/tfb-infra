#!/bin/bash
# Point DNS_NAME at this boot's ephemeral external IP. The VM's service
# account may change records in that one subzone only.
#
# Retries for up to 10 minutes: right after the first apply, the VM's DNS
# permission can take minutes to propagate. Every step is inside the retry
# loop, so a metadata or API hiccup never ends the attempt early.
set -uo pipefail

md() {
  curl -sSf -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/$1"
}

update() {
  local ip project token
  ip=$(md instance/network-interfaces/0/access-configs/0/external-ip) || return 1
  project=$(md project/project-id) || return 1
  token=$(md instance/service-accounts/default/token | sed -E 's/.*"access_token":"([^"]+)".*/\1/') || return 1
  curl -sSf -X PATCH \
    -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" \
    -d "{\"rrdatas\": [\"$ip\"], \"ttl\": 60}" \
    "https://dns.googleapis.com/dns/v1/projects/$project/managedZones/$DNS_ZONE/rrsets/$DNS_NAME/A" >/dev/null || return 1
  echo "$DNS_NAME -> $ip"
}

deadline=$((SECONDS + 600))
until update; do
  if ((SECONDS >= deadline)); then
    echo "DNS update failed for 10 minutes; giving up until the next start" >&2
    exit 1
  fi
  echo "DNS update failed, retrying in 15s" >&2
  sleep 15
done
