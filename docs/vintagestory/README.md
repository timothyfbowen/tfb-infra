# Vintage Story server

A dedicated Vintage Story server for family play, run on a Compute Engine VM
that's stopped when nobody's playing.

| Piece | Where | Status |
|---|---|---|
| Server image | `docker/vintagestory/`, built by `.github/workflows/image-vintagestory.yml` | Live: `vintagestory-server:1.22.7` in Artifact Registry |
| VM stack | `live/vintagestory/`, in `us-east4` near the players | In review |
| Start/Stop website | The Django site's gamer pages | Planned (phase 3) |

Until the website exists, the server is started and stopped from the command
line: see [operations.md](operations.md).

## VM stack

`live/vintagestory/` is its own root module (own state, own CI plan and
apply, after `live/prod`). It looks up the foundation's `vpc-prod`, DNS zone
and `containers` registry by name.

- **VM:** `e2-standard-2` on Container-Optimized OS (Google's hardened,
  auto-updating container host), shielded VM, OS Login. systemd runs the
  image with host networking and the world disk at `/data`. Boot
  configuration is cloud-init in `files/`, rewritten on every boot.
- **World disk:** `vintagestory-world`, separate from the VM, formatted on
  first boot only, `prevent_destroy`, daily snapshots kept 14 days.
- **Network:** subnet `sb-prod-us-east4` in `vpc-prod`. Port 42420 TCP/UDP is
  open to the internet (the game's whitelist decides who plays); SSH only
  from Google's IAP range. An ephemeral public IP, free while stopped.
- **DNS:** `play.timothyfbowen.com` is its own subzone, delegated (with
  DNSSEC) from the main zone. The VM updates its A record on boot and may
  change only that subzone, never the domain's mail records.
- **Identity:** the `vintagestory-vm` service account can pull from the
  `containers` repository, write logs and metrics, and edit the `play`
  subzone. Nothing else.
- **Stopping:** graceful shutdown (10 minutes), idle auto-stop (20 minutes
  without players) and a 12-hour limit per start; see
  [operations.md](operations.md#take-it-down).

**Cost** (rough, us-east4 list prices from memory): about $0.07/hour while
running, plus about $3/month whether running or not (30 GB of disks, the
DNS subzone, incremental snapshots).

## Server image

`docker/vintagestory/` builds the dedicated server from the official release
tarball (SHA-256 verified) on Microsoft's .NET 10 runtime image, running as a
non-root user. World, config, logs and mods live in `/data`.

- **Graceful stop:** `docker stop -t 120 <container>` sends `/stop` to the
  console, which saves the world before exiting.
- **Console commands:** `docker exec <container> vs-console "/whitelist add Name"`;
  output appears in `docker logs`.
- **Readiness:** the container is `healthy` once this boot's
  `server-main.log` reports the server accepts players. The game port opens
  earlier, while mods are still loading.
- **Updating the game:** bump `VS_VERSION` and `VS_SHA256` together in the
  Dockerfile (versions and checksums come from
  `https://api.vintagestory.at/stable.json`), then set `image_tag` in
  `live/vintagestory/` in a second PR. This is always done by hand: a game
  update can break an existing world, so snapshot first. Renovate only
  updates the .NET 10 base image digest; its rebuild keeps the same game
  version tag, and the VM picks up the patched image on its next start.
- **Old images:** game-version tags are kept forever by the registry's
  cleanup policy, so the running version and anything to roll back to never
  disappear; `sha-<commit>` tags expire after 30 days.
- **CI** (`.github/workflows/image-vintagestory.yml`): PRs build and scan;
  `main` also pushes `:<version>` and `:sha-<commit>` to Artifact Registry as
  `image-publisher`, which can write to the `containers` repository only.
  Accepted scan findings are in `docker/vintagestory/.trivyignore`, each with
  a reason and an expiry date. The small `*.dockerbuild` artifact attached to
  each run is the build record (logs and timings), not the image.
- **Local build** (Apple Silicon needs the platform flag):
  `docker build --platform linux/amd64 -t vintagestory-server docker/vintagestory`

The image contains the game's server binaries, so keep it in the private
Artifact Registry and don't publish it.
