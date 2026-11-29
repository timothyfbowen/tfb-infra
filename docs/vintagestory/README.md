# Vintage Story server

A dedicated Vintage Story server for family play, run on a Compute Engine VM
that's stopped when nobody's playing.

| Piece | Where | Status |
|---|---|---|
| Server image | `docker/vintagestory/`, built by `.github/workflows/image-vintagestory.yml` | Live: `vintagestory-server:1.22.7` in Artifact Registry |
| VM stack | `live/vintagestory/` (VM, world disk, firewall, IAP SSH, snapshots, DNS) in `us-east4` | Planned |
| Start/Stop website | The Django site's gamer pages | Planned (phase 3) |

Until the website exists, the server is started and stopped from the command
line: see [operations.md](operations.md).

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
  `https://api.vintagestory.at/stable.json`).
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
