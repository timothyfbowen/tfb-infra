# Vintage Story server

A dedicated Vintage Story server for family play, run on a Compute Engine VM
that's stopped when nobody's playing.

| Piece | Where | Status |
|---|---|---|
| Server image | `docker/vintagestory/`, built by `.github/workflows/image-vintagestory.yml` | Live: `vintagestory-server:1.22.7` in Artifact Registry |
| VM stack | `live/vintagestory/`, in `us-east4` near the players | In review |
| Start/Stop website | The Django site's gamer pages (tfblog's `add-gamer-login`) | VM side and grants here; the panel is in review in tfblog |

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
- **Website access:** the site's runtime account, `tfblog-run`, may read,
  start and stop this one VM and read its server password; see
  [Website panel](#website-panel).
- **Stopping:** graceful shutdown (10 minutes), idle auto-stop (20 minutes
  without players) and a 12-hour limit per start; see
  [operations.md](operations.md#take-it-down).

**Cost** (rough, us-east4 list prices from memory): about $0.07/hour while
running, plus about $3/month whether running or not (30 GB of disks, the
DNS subzone, incremental snapshots).

## Website panel

The site's gamers panel (tfblog's `add-gamer-login` change, design decisions
2 and 6) starts and stops the server and says when players can join. It
needs two things from this stack.

**State, as guest attributes.** `publish-state.service`
(`live/vintagestory/files/publish-state.sh`) writes these under
`vintagestory/` through the metadata server, from boot until the VM stops.
Only the VM can write them; they're enabled with the
`enable-guest-attributes` metadata key.

| Key | Value |
|---|---|
| `state` | `starting`; `ready` once the container is healthy (the same signal as the image's health check); `stopping` once the VM is shutting down |
| `phase` | While starting: `booting` (container not running yet: image pull, world disk) or `loading` (game running, not healthy yet). Deleted once ready |
| `players` | Established connections to the game port, the count `idle-stop.sh` stops on |
| `player_names` | Once ready, a JSON list of in-game names, kept from this boot's join and leave lines in `server-main.log`. Published only while it matches `players`, otherwise deleted |
| `log_tail` | While starting, a JSON list of the last 8 lines of this boot's `server-main.log`: IPv4 and IPv6 addresses replaced by `[address]`, non-ASCII characters by `?`, each cut to 160 characters. Deleted once ready |
| `updated` | Unix time of the last pass, written last and only when the pass's other writes worked, so the site can ignore values left over from an earlier boot or a failed pass |

Google asks for no more than 10 guest-attribute queries a minute per VM and
bursts under 3 a second, warning that attributes being written may be
dropped otherwise
([guest attributes](https://docs.cloud.google.com/compute/docs/metadata/manage-guest-attributes),
"When to use guest attributes"). The page doesn't say whether that counts
the VM's writes, the API's reads or both. So the publisher writes only
values that changed, half a second apart, every 15 seconds while starting
(about 8 writes a minute) and every 30 once ready (2 to 3). Every 5
minutes it writes all values again anyway, in case Google dropped one.
Values are a few KB at most against a 256 KiB limit per value.

**Stopping.** An idle stop is a poweroff from inside the VM, so the
instance stays `RUNNING` while the world saves (up to 2 minutes).
`publish-stopping.service` is ordered after the game, so on shutdown its
stop runs first: it writes `state=stopping` and the publisher's loop ends.
A shutdown during the image pull, before the game has started, skips it;
the site then keeps showing "starting" until the instance stops.

Player names come from the game's own messages in VintagestoryLib 1.22.7:
`<name> <address> joins.`, `Player <name> left.` and
`Player <name> got removed. Reason: ...`; chat lines are skipped, so a
player can't fake them. `/list clients` (its reply does land in
`server-main.log`) was the alternative, but it would write a console
command and its reply into the log every pass while people play. The
join-line approach was chosen first and has to be confirmed with a real
player; when it's wrong, the count check removes the names rather than
showing wrong ones.

**Access for `tfblog-run`**, all in `live/vintagestory`:

- The custom role `vintagestoryOperator` (`compute.instances.get`,
  `getGuestAttributes`, `start`, `stop`), granted on the `vintagestory`
  instance only. No project role, no `setMetadata`, no SSH, no delete. A
  stop from the site is the same graceful stop as `gcloud compute
  instances stop`: the world saves.
- No `iam.serviceAccounts.actAs` on `vintagestory-vm`: Google lists only
  `compute.instances.start` and `stop` for starting and stopping an
  instance
  ([stop and start](https://docs.cloud.google.com/compute/docs/instances/stop-start-instance));
  `actAs` is for attaching a service account to an instance, at creation
  or by reconfiguring it.
- `roles/secretmanager.secretAccessor` on `vintagestory-server-password`
  only, so the panel can show the password to players.

The site finds them through env vars set in `live/tfblog` (`GAMESERVER_*`),
which repeat this stack's zone, instance, hostname and secret names.
Because this stack looks up `tfblog-run`, `live/tfblog` must be applied
before it on a brand-new project (CI runs the two side by side: rerun
`vintagestory` after `tfblog`'s first apply). None of this adds cost.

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
  `world.json` is applied, a stop saves cleanly, and the log has no errors
  beyond the known, explained ones in its `known_errors`); `main` also pushes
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
game). Some mods must also be installed by each player (the *Players need it*
column): players download them as one bundle from the site's gamers panel
([client-mods.md](client-mods.md)).

| Mod | Version | Players need it | What it does |
|---|---|---|---|
| [Terra Prety](https://mods.vintagestory.at/terraprety) | 7.11.2-pre.1 | No | Landscape overhaul: continents, coastlines, islands, tall mountain ranges |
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
| [Aldi's Classes](https://mods.vintagestory.at/aldiclasses) | 2.4.5 | Yes | Character classes (needs Expanded Matter) |
| [Attribute Rendering Library](https://mods.vintagestory.at/attributerenderinglibrary) | 3.2.0 | Yes | Library for item and block variants (Notice Board needs it) |
| [BedSpawn](https://mods.vintagestory.at/bedspawn) | 1.7.1 | Yes | Sleeping in a bed sets your return point |
| [Butchering](https://mods.vintagestory.at/butchering) | 1.14.3 | Yes | More steps to processing animals, for more yield |
| [QP's Chisel Tools](https://mods.vintagestory.at/chiseltools) | 1.17.9 | Yes | Tools that make chiseling in survival practical |
| [CommonLib-Forked](https://mods.vintagestory.at/commonlibforked) | 2.8.1 | Yes | Library (Stone Quarry Forked needs it) |
| [Expanded Matter](https://mods.vintagestory.at/em) | 3.8.3 | Yes | Library of ore, material and item variants (Aldi's Classes needs it) |
| [Salty's Falling Trees](https://mods.vintagestory.at/fallingtrees) | 0.5.2 | Yes | Chopped trees fall over physically |
| [Firepits Show Fuel](https://mods.vintagestory.at/show/mod/38034) | 2.0.2 | Yes | Firepits show the fuel they're burning |
| [Food Shelves](https://mods.vintagestory.at/foodshelves) | 3.1.1 | Yes | Shelves and storage for food |
| [Herbarium](https://mods.vintagestory.at/herbarium) | 1.4.4 | Yes | Plant library (Wildcraft: Fruits and Nuts needs it) |
| [Millwright](https://mods.vintagestory.at/millwright) | 1.3.5 | Yes | Better windmills, rotors, axles and brakes |
| [(Not Only) Spear Expansion](https://mods.vintagestory.at/show/mod/11264) | 0.4.1 | Yes | Spears, pikes and other vanilla-style weapons |
| [Notice Board](https://mods.vintagestory.at/noticeboard) | 3.0.5 | Yes | Boards to post and read notes for other players |
| [Primitive Survival](https://mods.vintagestory.at/primitivesurvival) | 5.1.4 | Yes | Fishing, trapping, irrigation, smokers and more |
| [Rivers](https://mods.vintagestory.at/rivers) | 5.0.3 | Yes | Worldgen: large flowing rivers out to the ocean; Watersheds' streams feed into them |
| [Shipwright](https://mods.vintagestory.at/shipwright) | 1.5.1 | Yes | Sailed and rowed boats |
| [Stone Quarry: Forked](https://mods.vintagestory.at/show/mod/47429) | 3.5.3 | Yes | Quarries that yield stone slabs |
| [Tankards, Goblets and More!](https://mods.vintagestory.at/tankardsandgoblets) | 1.4.4 | Yes | Tankards, goblets and other drinking vessels |
| [VS Roofing](https://mods.vintagestory.at/vsroofing) | 2.1.2 | Yes | Gridless roof building |
| [Wildcraft: Fruits and Nuts](https://mods.vintagestory.at/wildcraftfruit) | 1.5.0 | Yes | Over 200 fruit, berry and nut plants for different climates |

**Adding or changing a mod:**

1. `docker/vintagestory/moddb-release.sh <alias> [version]` prints the
   pinned `ADD` line and what to check: tested game versions, whether
   players need it, dependencies.
2. Add the line (and a row above) in a PR. CI's smoke test boots a fresh
   world with it.
3. Deploy with an `image_tag` PR after a snapshot. Worldgen mods only affect
   chunks generated after they're added, so add those before a world is
   started; removing a mod can damage a world.
4. If players need it, rebuild and upload their bundle with
   `docker/vintagestory/client-mods-bundle.sh --upload`
   ([client-mods.md](client-mods.md#for-maintainers)).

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
| Falling blocks | On: unsupported sand and gravel fall (Falling Trees needs this; it builds on the game's falling blocks) | `allowFallingBlocks: "true"` |
| Block gravity | Sand and gravel only: soil, forest floor, peat and snow stay put, so stream banks hold (Watersheds warns that soil gravity breaks its streams). The game's default; set so it can't drift | `blockGravity: "sandgravel"` |
| Days per month | 12 (9.6 real hours; default 9) | `daysPerMonth: "12"` |
| Grace timer | 3 days before monsters spawn (default none) | `graceTimer: "3"` |

Key names, values and defaults come from the game's own 1.22.7 definitions
in `Mods/VSSurvivalMod.dll`: the world config list, and the `surviveandbuild`
play style preset, which sets `polarEquatorDistance` 100000,
`propickNodeSearchRadius` 6, `daysPerMonth` 9, `temporalGearRespawnUses` 20
and `temporalStormSleeping` 0 among others. Our values override the preset
(checked in a running world, and by the smoke test); everything else is the
preset or the game's default.
Which blocks fall: sand, gravel and other loose blocks have a falling
behavior of their own; soil, forest floor, peat and snow blocks get one only
when `blockGravity` is `sandgravelsoil` (the game's
`assets/survival/patches/fallingblocks.json`). Falling needs
`allowFallingBlocks` on either way; cave-ins (`caveIns`) are separate and
off by default.

**Current world:** the second, created 2026-12-05 with build
`1.22.7-f185f9f` (the players' 32 mods, sand and gravel gravity), seed
**83955706** (random; read with `/info seed`). Same seed, settings and
worldgen mods regenerate the same terrain, not what's been built.

**First world:** created 2026-11-29 with build `1.22.7-b7a9d40`, seed
1401101772, 11 mods. Its last state is in the snapshot
`vintagestory-world-20261204-2240-world1-final`, kept until deleted.
Restoring it needs a build with its mods (the registry keeps played builds).
