# Running the Vintage Story server from the command line

The VM is the only thing that's started and stopped. The world lives on a
separate disk (`vintagestory-world`) that survives stops, and you pay for the
VM only while it runs. Until the Start/Stop website exists, this is how the
server is operated.

## Setup

Run these from inside this repo so the `tfb` gcloud configuration is active
(see the root README's first-time setup), logged in with your Workspace
account. SSH goes only through IAP, so the VM has no open SSH port; every
`ssh` command below uses `--tunnel-through-iap`.

The commands use `$VM` and `$ZONE`. mise sets them whenever you're inside
the repo (`[env]` in `mise.toml`); check with `echo "$VM $ZONE"`. Outside
mise, read them from the stack's outputs instead:

```sh
cd live/vintagestory
tofu init -backend-config="bucket=tfb-prod-96a8-tfstate"   # once per machine
VM=$(tofu output -raw instance_name)
ZONE=$(tofu output -raw zone)
```

## Bring it up

1. **Start the VM.**
   ```sh
   gcloud compute instances start "$VM" --zone "$ZONE"
   ```
   On boot, the VM mounts the world disk, pulls the pinned image, starts the
   `vintagestory` container under systemd, and points
   `play.timothyfbowen.com` at its new IP.

2. **Wait until it's ready** (about 1–2 minutes; the very first boot
   generates the world and takes longer). The port opens before the server
   accepts players, so wait for the container's health status:
   ```sh
   gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap \
     --command 'sudo docker inspect -f "{{.State.Health.Status}}" vintagestory'
   ```
   `starting` means it's still loading; `healthy` means players can join.

3. **Connect** from the game: *Multiplayer → Add server →
   `play.timothyfbowen.com`* (port 42420 is the default), with the server
   password. Players install the client mods first
   ([client-mods.md](client-mods.md)).

   The name is updated by the VM on every boot (60-second TTL). `play` is its
   own Cloud DNS zone, delegated from the domain's zone with NS records. If the name ever looks stale, the VM's
   current IP is:
   ```sh
   gcloud compute instances describe "$VM" --zone "$ZONE" \
     --format='value(networkInterfaces[0].accessConfigs[0].natIP)'
   ```

## Take it down

```sh
gcloud compute instances stop "$VM" --zone "$ZONE"
```

That's all it takes: the world is saved on the way down. The VM has
Compute Engine [graceful shutdown](https://docs.cloud.google.com/compute/docs/instances/graceful-shutdown-overview)
enabled with a 10-minute limit. A stop puts the VM in `PENDING_STOP`, and a
watcher service on the VM sees that in the `shutdown-details/stop-state`
metadata key and powers the VM off. Powering off stops the container first (which sends
`/stop`, so the world saves, in about 30 seconds). Billing ends when the
save finishes, not after 10 minutes.

Every way the server stops goes through that same container stop: this
command, the idle auto-stop, the time limit, and later the website. Don't
pass `--no-graceful-shutdown`.

You don't have to remember to stop it:

- **Idle auto-stop:** the VM powers itself off after 20 minutes with no
  players connected, counted from boot, so a start nobody uses also ends.
- **Hard limit:** Compute Engine stops the VM 12 hours after each start, even
  if the VM itself is stuck.

Both are variables in `live/vintagestory/variables.tf`.

## Check on it

```sh
# RUNNING, PENDING_STOP (saving), STOPPING, TERMINATED (= stopped), ...
gcloud compute instances describe "$VM" --zone "$ZONE" --format='value(status)'

# Follow the server log
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap \
  --command 'sudo docker logs -f --tail 50 vintagestory'

# The VM's own services (game, idle-stop, graceful-stop, mark-played,
# publish-state, update-dns, world-disk)
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap \
  --command 'sudo systemctl status vintagestory idle-stop graceful-stop mark-played publish-state update-dns world-disk'

# What the website sees: state, players, and while starting the phase and
# log tail (README.md#website-panel)
gcloud compute instances get-guest-attributes "$VM" --zone "$ZONE" \
  --query-path=vintagestory/
```

## Logs

**Cloud Logging** works even while the VM is stopped. Game output arrives as
`cos_containers` entries and systemd/Docker as `cos_system`, with the text in
`jsonPayload.message` (or `jsonPayload.MESSAGE`), not `textPayload`:

```sh
# Everything from the last 2 hours, minus the health check every 10 seconds
gcloud logging read 'resource.type="gce_instance" AND NOT jsonPayload.message:"vs-healthcheck"' \
  --freshness=2h --order=asc --limit=5000 \
  --format='value(timestamp,logName.basename(),jsonPayload.message,jsonPayload.MESSAGE,textPayload)'

# Just the world saves (the game autosaves every 5 minutes)
gcloud logging read 'resource.type="gce_instance" AND logName:"cos_containers" AND jsonPayload.message:"World saved"' \
  --freshness=1d --order=asc --format='value(jsonPayload.message)'
```

**Live, on the VM:** the game's output and the stop services in one stream
(Ctrl-C to quit). Leave it running in one tab while you stop the VM from
another to watch the stop happen:

```sh
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap --command \
  'sudo journalctl -f -n 20 -u vintagestory -u graceful-stop -u idle-stop'
```

During a stop it shows the whole sequence: `Graceful stop requested`, the
game's `/stop`, `World saved!`, `Stopped the server!`, then
`Stopped vintagestory.service` (about a second in all). The session ends
when the VM powers off. For systemd's messages right up to power-off, use
the serial console instead:
`gcloud compute instances tail-serial-port-output "$VM" --zone "$ZONE"`.

The logging agent stops early during a shutdown, so **the final save and
stop never reach Cloud Logging**. To check how a stop went, read it on the
VM after the next start, in either place:

```sh
# The game's own log: each start moves the previous run's logs into
# Logs/Archive/<start time>/
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap --command \
  'd=/mnt/disks/world/data/Logs/Archive; sudo tail -15 "$d/$(sudo ls -t $d | head -1)/server-main.log"'

# The previous boot's journal: what stopped it, e.g. "No players for 20
# minutes: powering off" (idle-stop) or "Graceful stop requested" (a gcloud
# stop). The journal keeps earlier boots too: journalctl --list-boots
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap --command \
  'sudo journalctl -b -1 -u idle-stop -u graceful-stop --no-pager -o cat'
```

A good stop ends with `World saved!`, `Stopped the server!` and
`Shut down command executed`.

## Console commands

Run any server command through `vs-console`. The output appears in the
container log, not in your terminal.

```sh
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap \
  --command 'sudo docker exec vintagestory vs-console "/op PlayerName"'
```

`/op PlayerName` makes someone an admin. There's no whitelist: anyone with
the server password can join (below).

## Server password

The server has no whitelist, so the password is the only access control.
Give it to players directly; it isn't stored in the repo. It lives in
Secret Manager (`vintagestory-server-password`, the `password_secret`
output), and the VM applies it on every start. **The server refuses to
start without one**, so a new or rebuilt setup needs a password before its
first start.

Set or change it, then restart the server for it to take effect:

```sh
printf %s 'the-new-password' | gcloud secrets versions add vintagestory-server-password --data-file=-
```

`printf %s` keeps a trailing newline out of the password. Old versions stay
in Secret Manager (each costs about $0.06/month beyond the free 6); disable
or destroy them with `gcloud secrets versions disable|destroy <n>
--secret=vintagestory-server-password`.

The game also keeps the password, in plain text, in `serverconfig.json` on
the world disk, which only IAM-authorized admins can reach. Secret Manager
stays the source of truth: changes made on the disk are overwritten at the
next start.

## Changing the server

Settings like the game version, machine type and idle time are in
`live/vintagestory/` and change through a PR like any other infra. The VM
reads its boot configuration on each start, so a change takes effect the next
time the server starts. Changing the machine type stops a running VM (saving
the world) to apply it.

## Deploying a new image (game update, mod change, base image patch)

Merging an image change never touches the server: the VM pins an exact
build (`image_tag = "<game version>-<commit>"`). Deploying is always two PRs:

1. **Change the image** (`docker/vintagestory/`): bump the game version, or
   add, update or remove a mod (see [README.md](README.md#mods)). CI builds
   it, smoke-tests a fresh world with it, and on merge pushes
   `vintagestory-server:<game version>-<commit>`. The run's summary shows
   the tag.
2. **Snapshot the world** (see Backups below), then **set `image_tag`** in
   `live/vintagestory/variables.tf` to that tag and merge. The VM runs it
   from its next start.

To roll back, set `image_tag` to the previous build. If the world was
started with the new image, restore the snapshot too: a world opened with a
mod may not load cleanly without it.

**Which builds stay available:** the first time a player connects, the VM
tags its build `played-<build>`, and the registry keeps played builds
forever. Other builds are kept while they're among the 10 newest or younger
than 30 days. So every build a world has been played on can be rolled back
to; a build that was deployed but never played can eventually expire. List
them with:

```sh
gcloud artifacts docker tags list \
  us-central1-docker.pkg.dev/tfb-prod-96a8/containers/vintagestory-server
```

## Starting a fresh world

The image creates a new world from `docker/vintagestory/world.json` (world
height, worldgen settings) whenever there's no save on the world disk.
Existing worlds are never changed by it. To start over, e.g. after changing
worldgen mods or `world.json`:

1. Snapshot the world disk (Backups below), even if you don't plan to keep
   the old world.
2. Start the VM, stop the game, and remove the old world, its mod configs
   and mod data (`ModData/<world id>/`, e.g. Watersheds' stream maps), the
   world cache and `serverconfig.json`. Removing the config means the
   new world gets exactly `world.json` plus the game's defaults, with
   nothing left over from the old one. Player roles (admins) are kept:
   they're in `Playerdata/`. The password and `server.json` settings are
   applied again on the next start.
   ```sh
   gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap --command \
     'sudo systemctl stop vintagestory idle-stop mark-played &&
      cd /mnt/disks/world/data &&
      sudo rm -rf Saves ModConfig ModData Cache serverconfig.json &&
      sudo systemctl poweroff'
   ```
3. If this goes with an image change, deploy it now (above).
4. Start the VM. The first boot generates the new world, which takes several
   minutes with the worldgen mods; wait for `healthy` as usual.
5. Record the new world's seed in `docs/vintagestory/README.md`. The game
   prints it with the `/info seed` console command (tested on 1.22.7;
   there's no `/seed`):
   ```sh
   gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap --command \
     'sudo docker exec vintagestory vs-console "/info seed"; sleep 2;
      sudo docker logs --tail 3 vintagestory'
   ```

## Backups

The world disk is snapshotted daily at 08:00 UTC and snapshots are kept for
14 days, including after the disk is deleted. Take one by hand before risky
changes such as adding mods.

**Take it with the VM stopped.** The disk can be snapshotted while the game
runs, but the snapshot then holds whatever was on disk at that moment, not
the game's last save: it may catch a save half-written. A VM stopped the
usual way (not `--no-graceful-shutdown`) has run the game's `/stop`, which
saves the world (graceful shutdown, above), so the snapshot holds a
complete save. The VM doesn't need to be
running: the disk stays in place while it's stopped.

Manual snapshots are labeled `kind=manual` and say why they were taken.
The schedule deletes only its own snapshots, so these are kept until
someone deletes them; the label and description are how you'll know later
which ones still matter:

```sh
gcloud compute disks snapshot vintagestory-world --zone "$ZONE" \
  --snapshot-names "vintagestory-world-$(date +%Y%m%d-%H%M)-<short-reason>" \
  --labels kind=manual \
  --description "<why: what's about to change, which world, build or seed>"
```

For example `vintagestory-world-20261204-2240-world1-final`, described as
"Last state of the first world (seed 1401101772, created 2026-11-29)
before starting the second world". List them with:

```sh
gcloud compute snapshots list --filter "labels.kind=manual" \
  --format "table(name, creationTimestamp, description)"
```

Snapshots from before this convention (2026-12-06) aren't labeled: they're
the ones not auto-created by the schedule (`autoCreated` false).

## Removing the server entirely

Stopping the VM is the normal "down". `tofu destroy` in `live/vintagestory/`
deletes the infrastructure, but the world disk has `prevent_destroy`, so the
destroy fails until that's removed on purpose. Snapshot the disk first.
