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
  open to the internet (the server password decides who plays); SSH only
  from Google's IAP range. An ephemeral public IP, free while stopped.
- **DNS:** `play.timothyfbowen.com` is its own subzone, delegated (with
  DNSSEC) from the main zone. The VM updates its A record on boot and may
  change only that subzone, never the domain's mail records.
- **Identity:** the `vintagestory-vm` service account can pull from the
  `containers` repository and create tags there (to mark a build as
  played), write logs and metrics, and edit the `play` subzone. Nothing
  else.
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
- **Console commands:** `docker exec <container> vs-console "/op Name"`;
  output appears in `docker logs`.
- **Readiness:** the container is `healthy` once this boot's
  `server-main.log` reports the server accepts players. The game port opens
  earlier, while mods are still loading.
- **Updating the game:** bump `VS_VERSION` and `VS_SHA256` together in the
  Dockerfile (versions and checksums come from
  `https://api.vintagestory.at/stable.json`). Always by hand: a game update
  can break an existing world. Renovate only updates the .NET 10 base image
  digest.
- **Deploying:** the VM pins one exact build, `:<game version>-<commit>`, so
  no image change (game, mods, base image patch) reaches the server until
  an `image_tag` PR deploys it, after a snapshot. See
  [operations.md](operations.md#deploying-a-new-image-game-update-mod-change-base-image-patch).
- **Old images:** builds a world has been played on are tagged
  `played-<build>` by the VM and kept forever; the rest expire after 30
  days unless they're among the 10 newest. See
  [operations.md](operations.md#deploying-a-new-image-game-update-mod-change-base-image-patch).
- **CI** (`.github/workflows/image-vintagestory.yml`): PRs build, scan and
  smoke-test (`smoke-test.sh`: a fresh world boots healthy, every mod loads,
  `world.json` is applied, a stop saves cleanly); `main` also pushes
  `:<version>-<commit>` and `:<version>` (newest build) to Artifact Registry
  as `image-publisher`, which can write to the `containers` repository only.
  Accepted scan findings are in `docker/vintagestory/.trivyignore`, each with
  a reason and an expiry date. The small `*.dockerbuild` artifact attached to
  each run is the build record (logs and timings), not the image.
- **Local build** (Apple Silicon needs the platform flag):
  `docker build --platform linux/amd64 -t vintagestory-server docker/vintagestory`

The image contains the game's server binaries, so keep it in the private
Artifact Registry and don't publish it.

## Mods

Mods are part of the image: each is one `ADD` line in the Dockerfile's mods
stage, pinned by version and SHA-256, and loaded from
`/opt/vintagestory-mods` (the install's own `Mods/` is reserved for the base
game). Some mods must also be installed by each player: those are listed,
with exact versions and install steps, in [client-mods.md](client-mods.md).

| Mod | Version | Players need it | What it does |
|---|---|---|---|
| [Terra Prety](https://mods.vintagestory.at/terraprety) | 7.11.1 | No | Landscape overhaul: continents, coastlines, islands, tall mountain ranges |
| [Algernon's Watersheds](https://mods.vintagestory.at/algernonswatersheds) | 7.0.6 | Yes | Streams, rivers, erosion, groundwater; made to pair with Terra Prety |
| [BetterRuins](https://mods.vintagestory.at/betterruins) | 0.6.5 | Yes | 600+ structures: ruins, villages, story locations |
| [From Golden Combs](https://mods.vintagestory.at/fromgoldencombs) | 2.1.0 | Yes | Deeper beekeeping: ceramic and Langstroth hives, pollination boosts crops |
| [Player Corpse (Azu Modded)](https://mods.vintagestory.at/playercorpseforkedazu) | 1.16.0 | Yes | On death, your items stay in a corpse you can go back to; admins can restore them with `/returnthings` |
| [Alchemy](https://mods.vintagestory.at/alchemy) | 2.1.25 | Yes | Potions brewed in a cauldron: drink, coat weapons, or throw; handbook guide in game |
| [NDL ExpandedGrowth: Flowers](https://mods.vintagestory.at/show/mod/33677) | 2.6.2 | Yes | Propagation hives grow flowers (alchemy ingredients) |
| [NDL ExpandedGrowth: Mushrooms](https://mods.vintagestory.at/ndlexpandedgrowthmushrooms) | 2.4.4 | Yes | Mushroom troughs and spores. Has an open crash report on 1.22.7 servers (see the Dockerfile) |
| [Sickle [Mold Update]](https://mods.vintagestory.at/show/mod/79152) | 1.1.0 | Yes | Sickles for gathering wild crops, reeds, flowers and mushrooms |
| [Shelf Obsessed](https://mods.vintagestory.at/shelfobsessed) | 2.2.2 | Yes | More items fit on shelves, display cases and racks |
| [Visible Ores And Minerals](https://mods.vintagestory.at/visibleoresandminerals) | 1.4.3 | Yes | Ore blocks show 3D ore bits, so ores are easy to spot. Visual only |

**Adding or changing a mod:**

1. `docker/vintagestory/moddb-release.sh <alias> [version]` prints the
   pinned `ADD` line and what to check: tested game versions, whether
   players need it, dependencies.
2. Add the line (and a row above, plus one in
   [client-mods.md](client-mods.md) if players need it) in a PR. CI's smoke
   test boots a fresh world with it.
3. Deploy with an `image_tag` PR after a snapshot. Worldgen mods only affect
   chunks generated after they're added, so add those before a world is
   started; removing a mod can damage a world.

Mod settings live in `/data/ModConfig/` on the world disk (per world), not
in the image.

## Server settings

Unlike world settings, these are applied on **every** start, so the repo
and Secret Manager always win over edits made on the disk:

- `docker/vintagestory/server.json`, merged into `serverconfig.json`:
  `WhitelistMode: 1`, which is the game's `Off` (anyone with the password
  can join). The game's `Default` (0) means whitelisted players only on a
  dedicated server.
- The server password, from Secret Manager (see
  [operations.md](operations.md#server-password)). Required: without one the
  image refuses to start. It's applied with output suppressed, because
  `--setconfig` prints every value it sets.

## World settings

A new world is created from `docker/vintagestory/world.json`, which the
entrypoint merges into `serverconfig.json` with the server's `--setconfig`
when there's no save yet (see
[operations.md](operations.md#starting-a-fresh-world)). Current settings,
following Terra Prety's recommendations:

| Setting | Value | Key |
|---|---|---|
| Play style | Standard (Survive and Build) | `PlayStyle: surviveandbuild` |
| World height | 448 | `MapSizeY` |
| Landform scale | 300% | `landformScale: "3"` |
| Upheaval | 0% (Watersheds' streams need it off) | `upheavelCommonness: "0"` |
| Walk speed | Slightly faster | `playerMoveSpeed: "1.75"` |
| Pole to equator | 50,000 blocks (Standard's preset is 100,000): other climates within reach | `polarEquatorDistance: "50000"` |
| World edge | Blocked (can't fall off) | `worldEdge: "blocked"` |
| World map | Colorful, not parchment | `colorAccurateWorldmap: "true"` |
| Prospecting pick | Exact search, 8-block radius (Standard: 6) | `propickNodeSearchRadius: "8"` |
| Fire spread | Off | `allowFireSpread: "false"` |
| Falling blocks | Off: nothing falls, so block gravity has no effect | `allowFallingBlocks: "false"` |
| Days per month | 12 (9.6 real hours; default 9) | `daysPerMonth: "12"` |
| Grace timer | 3 days before monsters spawn (default none) | `graceTimer: "3"` |

Key names, values and defaults come from the game's own 1.22.7 definitions
in `Mods/VSSurvivalMod.dll`: the world config list, and the `surviveandbuild`
play style preset, which sets `polarEquatorDistance` 100000,
`propickNodeSearchRadius` 6, `daysPerMonth` 9, `temporalGearRespawnUses` 20
and `temporalStormSleeping` 0 among others. Our values override the preset
(checked in a running world, and by the smoke test); everything else is the
preset or the game's default.

**Current world:** created 2026-11-29 with build `1.22.7-b7a9d40`, seed
**1401101772** (random; read with `/info seed`). Same seed, settings and
worldgen mods regenerate the same terrain, not what's been built.
