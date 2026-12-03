#!/bin/bash
# Publish the server's state as guest attributes under vintagestory/, for
# the website's panel (tfblog's add-gamer-login design, decision 2). The
# site reads them with instances.getGuestAttributes; nothing on the VM
# accepts inbound requests and the VM holds no credential for the site.
#
#   state         starting, ready once the container is healthy, or
#                 stopping once the VM is shutting down (the world is saving)
#   phase         while starting: booting (container not running yet) or
#                 loading (game running, not healthy yet)
#   players       established connections to the game port (idle-stop.sh)
#   player_names  JSON list of in-game names, only while it matches players
#   log_tail      while starting: JSON list of this boot's last log lines,
#                 addresses masked, each cut short
#   updated       Unix time of the last pass, written last and only when
#                 the pass's other writes all worked
#
# `publish-state.sh stopping` is publish-stopping.service's stop command:
# on shutdown it runs before the game's stop, so the site stops inviting
# players while the world saves. The VM still shows RUNNING then (an idle
# stop is a poweroff from inside), so the site can't tell from the instance.
#
# Google asks for at most 10 guest-attribute queries a minute per VM and
# bursts under 3 a second, or attributes being written "might arbitrarily
# be removed" (docs.cloud.google.com/compute/docs/metadata/manage-guest-attributes,
# "When to use guest attributes"). So only changed values are written,
# half a second apart, and passes are slow: about 8 writes a minute while
# starting (updated + log_tail), 2 to 3 once ready. Values are written
# again every 5 minutes anyway, in case one was dropped.
set -uo pipefail

base=http://metadata.google.internal/computeMetadata/v1/instance/guest-attributes/vintagestory
log=/mnt/disks/world/data/Logs/server-main.log
port_hex=$(printf '%04X' "$GAME_PORT")
starting_interval=15
ready_interval=30
tail_lines=8
max_chars=160
refresh_seconds=300
# The stop command and the loop take turns (flock), and the loop ends for
# good once the stop command has left this marker (/run is cleared on boot).
lock=/run/vintagestory/publish-state.lock
stopping_marker=/run/vintagestory/publish-state.stopping

# What was last written for each key ("-" for deleted), so unchanged values
# aren't written again. Empty at start, so every key is written or deleted
# once: values from an earlier boot survive a stop.
declare -A written=()
failing=0

request() { # method key [value]; the value goes on stdin, never parsed by curl
  local out
  if out=$(printf %s "${3-}" | curl -sS -o /dev/null -w '%{http_code}' -X "$1" \
    -H "Metadata-Flavor: Google" ${3+--data-binary @-} "$base/$2" 2>&1) &&
    [[ $out == 200 || ($1 == DELETE && $out == 404) ]]; then
    ((failing)) && echo "Writing guest attributes works again"
    failing=0
    sleep 0.5
    return 0
  fi
  # Once per outage, not every pass (e.g. enable-guest-attributes is off).
  ((failing)) || echo "Writing guest attribute $2 failed ($1: $out)" >&2
  failing=1
  sleep 0.5
  return 1
}

# put and del clear pass_ok on failure, so the pass doesn't write updated.
put() {
  [[ ${written[$1]-} == "v:$2" ]] && return 0
  if request PUT "$1" "$2"; then written[$1]="v:$2"; else pass_ok=0; fi
}

del() {
  [[ ${written[$1]-} == "-" ]] && return 0
  if request DELETE "$1"; then written[$1]="-"; else pass_ok=0; fi
}

# Established TCP connections to the game port (same check as idle-stop.sh).
players() {
  awk -v port=":$port_hex" '$2 ~ port"$" && $4 == "01"' /proc/net/tcp /proc/net/tcp6 | wc -l
}

container() { # prints running, healthy or nothing
  docker inspect -f '{{if .State.Running}}{{if eq .State.Health.Status "healthy"}}healthy{{else}}running{{end}}{{end}}' \
    vintagestory 2>/dev/null
}

# This boot's log only: the same test as the image's vs-healthcheck, against
# the entrypoint's start marker inside the container.
fresh_log() {
  docker exec vintagestory test /data/Logs/server-main.log -nt /run/vs/started 2>/dev/null
}

# Non-empty lines on stdin to a JSON list of strings. Input is ASCII by then
# (clean), so only backslashes and quotes need escaping.
json_list() {
  local line out="" sep=""
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    line=${line//\\/\\\\}
    out+="$sep\"${line//\"/\\\"}\""
    sep=,
  done
  printf '[%s]' "$out"
}

# Printable ASCII only (anything else becomes ?), so cutting by bytes is
# cutting by characters and the JSON is always valid.
clean() {
  LC_ALL=C tr '\t' ' ' | LC_ALL=C tr -c '\n\040-\176' '?'
}

# Mask IPv6 first (full form, or any form with ::, which also covers
# IPv4-mapped ::ffff:1.2.3.4), then IPv4. Times like 22:06:11 have neither
# :: nor seven colons, so they survive. A four-part version number such as
# v1.0.0.0 gets masked too: harmless.
mask_addresses() {
  local h='[0-9A-Fa-f]{1,4}' q='[0-9]{1,3}(\.[0-9]{1,3}){3}'
  sed -E \
    -e "s/($h:){7}$h|($h(:$h)*)?::($h(:$h)*)?(:$q)?/[address]/g" \
    -e "s/$q/[address]/g"
}

log_tail() {
  if fresh_log; then
    tail -n "$tail_lines" "$log" | clean | mask_addresses | cut -c "1-$max_chars" | json_list
  else
    printf '[]'
  fi
}

# Names of the players in the game, from this boot's log: added on
# "<name> <address> joins.", removed on "Player <name> left." or
# "Player <name> got removed. Reason: ..." (VintagestoryLib 1.22.7's
# messages; untested with a real player when written, see
# docs/vintagestory/README.md). Chat lines are skipped, so a player can't
# fake either.
player_names() {
  fresh_log || return 1
  clean <"$log" | awk '
    $3 ~ /Chat/ { next }
    NF == 6 && $6 == "joins." { names[$4] = 1; next }
    $4 == "Player" && (NF == 6 && $6 == "left." || $6 == "got" && $7 == "removed.") { delete names[$5] }
    END { for (n in names) print n }' | sort
}

mkdir -p /run/vintagestory
exec 9>"$lock"

if [[ ${1-} == stopping ]]; then
  flock 9
  touch "$stopping_marker"
  pass_ok=1
  put state stopping
  del phase
  del log_tail
  del player_names
  ((pass_ok)) && request PUT updated "$(date +%s)"
  echo "State: stopping"
  exit 0
fi

echo "Publishing server state to guest attributes ($base)"
last_state=""
last_refresh=$(date +%s)
while true; do
  flock 9
  if [[ -e $stopping_marker ]]; then
    echo "Shutting down: stopping left to the stop command"
    exit 0
  fi

  # Forget what was written (deletions stay done), so every value is written
  # again: Google may drop a value, and nothing else would put it back.
  if (($(date +%s) - last_refresh >= refresh_seconds)); then
    for key in "${!written[@]}"; do
      [[ ${written[$key]} == v:* ]] && unset "written[$key]"
    done
    last_refresh=$(date +%s)
  fi

  pass_ok=1
  count=$(players)
  case $(container) in
    healthy) state=ready phase="" ;;
    running) state=starting phase=loading ;;
    *) state=starting phase=booting ;;
  esac
  [[ $state/$phase != "$last_state" ]] && echo "State: $state${phase:+ ($phase)}, $count players"
  last_state=$state/$phase

  put state "$state"
  put players "$count"
  if [[ $state == ready ]]; then
    del phase
    del log_tail
    # Published only when the names agree with the connection count; a
    # player still connecting (or a missed leave line) leaves them out.
    if names=$(player_names) && [[ $(grep -c . <<<"$names") -eq $count ]]; then
      put player_names "$(json_list <<<"$names")"
    else
      del player_names
    fi
  else
    put phase "$phase"
    put log_tail "$(log_tail)"
    del player_names
  fi
  # Written last, so the site can tell a live publisher from a stale one;
  # skipped after a failed write, so stale values never look fresh.
  ((pass_ok)) && request PUT updated "$(date +%s)"
  flock -u 9

  if [[ $state == ready ]]; then sleep "$ready_interval"; else sleep "$starting_interval"; fi
done
