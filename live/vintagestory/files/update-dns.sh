#!/bin/bash
# Point DNS_NAME at this boot's ephemeral external IP. The VM's service
# account may change records in that one subzone only.
set -euo pipefail

md() {
  curl -sSf -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/$1"
}

ip=$(md instance/network-interfaces/0/access-configs/0/external-ip)
project=$(md project/project-id)

for attempt in 1 2 3 4 5; do
  token=$(md instance/service-accounts/default/token | sed -E 's/.*"access_token":"([^"]+)".*/\1/')
  if curl -sSf -X PATCH \
    -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" \
    -d "{\"rrdatas\": [\"$ip\"], \"ttl\": 60}" \
    "https://dns.googleapis.com/dns/v1/projects/$project/managedZones/$DNS_ZONE/rrsets/$DNS_NAME/A" >/dev/null; then
    echo "$DNS_NAME -> $ip"
    exit 0
  fi
  echo "DNS update failed (attempt $attempt), retrying" >&2
  sleep $((attempt * 5))
done
exit 1
