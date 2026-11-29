# Running the Vintage Story server from the command line

> **Status: planned.** This is the operating procedure the VM stack
> (`live/vintagestory/`) is being built to support. None of these commands
> work until that stack is applied. The VM, zone, container and DNS names
> below are the planned ones; confirm them against the stack's outputs once
> it exists.

The VM is the only thing that's started and stopped. The world lives on a
separate persistent disk that survives stops, and you pay for the VM only
while it runs.

## Setup

Run these from inside this repo so the `tfb` gcloud configuration is active
(see the root README's first-time setup). You need your Workspace account
logged in (`gcloud auth login`) with permission to start, stop and SSH to the
VM.

```sh
VM=vintagestory
ZONE=us-east4-a
```

SSH goes only through IAP, so the VM needs no open SSH port. Every `ssh`
command below uses `--tunnel-through-iap`.

## Bring it up

1. **Start the VM.**
   ```sh
   gcloud compute instances start "$VM" --zone "$ZONE"
   ```
   On boot, systemd pulls the pinned image and starts the `vintagestory`
   container with the world disk mounted at `/data`, and the VM points
   `play.timothyfbowen.com` at its new IP.

2. **Wait until it's ready** (about 1–2 minutes). The port opens before the
   server accepts players, so wait for the container's health status rather
   than the port:
   ```sh
   gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap \
     --command 'sudo docker inspect -f "{{.State.Health.Status}}" vintagestory'
   ```
   `starting` means it's still loading; `healthy` means players can join.

3. **Connect** from the game: *Multiplayer → Add server →
   `play.timothyfbowen.com`* (port 42420 is the default). If DNS hasn't
   updated yet, use the VM's current IP:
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
watcher service on the VM sees that in the `shutdown-status` metadata key. It
stops the container (which sends `/stop`, so the world saves, in about 30
seconds), then powers the VM off. Billing ends when the save finishes, not
after 10 minutes.

This covers every stop: from the command line, from the idle auto-stop, or
from the website later. Don't pass `--no-graceful-shutdown`, which skips the
window and can lose recent progress.

You don't have to remember to stop it: the VM shuts itself down after about
20 minutes with no players, and after a hard time limit regardless.

## Check on it

```sh
# Is the VM running? (RUNNING, TERMINATED = stopped, STOPPING, ...)
gcloud compute instances describe "$VM" --zone "$ZONE" --format='value(status)'

# Follow the server log
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap \
  --command 'sudo docker logs -f --tail 50 vintagestory'
```

## Console commands

Run any server command through `vs-console`. The output appears in the
container log, not in your terminal.

```sh
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap \
  --command 'sudo docker exec vintagestory vs-console "/whitelist add PlayerName"'
```

## Removing the server entirely

Stopping the VM is the normal "down". To delete the infrastructure itself,
run `tofu destroy` in `live/vintagestory/`. Snapshot the world disk first,
because the world is the one thing that can't be rebuilt from this repo:

```sh
gcloud compute disks snapshot <world-disk> --zone "$ZONE" \
  --snapshot-names "vintagestory-world-$(date +%Y%m%d)"
```

The world disk will be protected from accidental deletion, so the destroy
stops there until that protection is removed on purpose.
