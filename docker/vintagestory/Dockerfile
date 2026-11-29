# syntax=docker/dockerfile:1.7
#
# Vintage Story dedicated server, built from the official release tarball.
# The image is for our private Artifact Registry only; don't publish it
# publicly (it contains the game's server binaries).

ARG DOTNET_RUNTIME=mcr.microsoft.com/dotnet/runtime:10.0-noble@sha256:0a0e20d12b84b081fb737fddb92d8d205edce9ac2dc62796d2aab30f03804498

# --- fetch and unpack the server ---------------------------------------------
FROM ${DOTNET_RUNTIME} AS fetch

# Bump both together; the checksum is verified at build time.
ARG VS_VERSION=1.22.7
ARG VS_SHA256=a7d4a520604590a96de812ee6c6baf4404d43d86cf1ec4fbac1b3a580b52c847

ADD --checksum=sha256:${VS_SHA256} \
    https://cdn.vintagestory.at/gamefiles/stable/vs_server_linux-x64_${VS_VERSION}.tar.gz \
    /tmp/vs_server.tar.gz

RUN mkdir /opt/vintagestory \
 && tar -xzf /tmp/vs_server.tar.gz -C /opt/vintagestory \
 && rm /opt/vintagestory/server.sh

# --- mods ---------------------------------------------------------------------
# Every mod the server runs, pinned by version and checksum. Generate a line
# with ./moddb-release.sh <alias> [version]. Worldgen mods only affect chunks
# generated after they're added, and removing a mod can damage a world:
# snapshot the world disk before deploying any change here.
# --chmod: files ADDed from a URL are root-only (0600) by default, and the
# server runs as a non-root user.
# Players need a mod too when its modinfo says requiredOnClient (the default);
# the game client offers to download those from the ModDB when joining.
FROM ${DOTNET_RUNTIME} AS mods

# Terra Prety 7.11.1: https://mods.vintagestory.at/terraprety
# Server only. Tagged up to 1.22.6, declares game >= 1.22.0; the stable
# release (7.11.2 is a pre-release). Built to be used with Watersheds.
ADD --chmod=0644 --checksum=sha256:e0f1d76776a2d5f1a165696105d0640b6a1fe7d7828de008293429d39a55127f \
    "https://moddbcdn.vintagestory.at/TerraPrety_7.11.1_715fd51be9abb554ee76420136f902f3.zip?dl=TerraPrety_7.11.1.zip" \
    /opt/vintagestory-mods/TerraPrety_7.11.1.zip

# Algernon's Watersheds 7.0.6: https://mods.vintagestory.at/algernonswatersheds
# Players need it too.
ADD --chmod=0644 --checksum=sha256:3e4d339f2d87df2dedadc89d5ce068c3b811a78aceff3c9313e6c532c4f0d865 \
    "https://moddbcdn.vintagestory.at/watersheds_7.0.6_efaf941cb3a5c39901e98b5cb84f49c5.zip?dl=watersheds_7.0.6.zip" \
    /opt/vintagestory-mods/watersheds_7.0.6.zip

# BetterRuins 0.6.5: https://mods.vintagestory.at/betterruins
# Players need it too. Config is a .yaml in ModConfig on the world disk.
ADD --chmod=0644 --checksum=sha256:89e80b5f2f6a2bba416911cf0c0b44d85b34cf6c2d717f9a14e445b9b26e2759 \
    "https://moddbcdn.vintagestory.at/BetterRuinsv0.6.5_65e4f5d676eb6d687ca5bf3364bb5b39.zip?dl=BetterRuinsv0.6.5.zip" \
    /opt/vintagestory-mods/BetterRuinsv0.6.5.zip

# From Golden Combs 2.1.0: https://mods.vintagestory.at/fromgoldencombs
# Players need it too. Beekeeping; no worldgen changes. Incompatible with
# Wild Farming's pollination. Config: fromgoldencombsserver.json in ModConfig.
ADD --chmod=0644 --checksum=sha256:f07ebc5244835332d95be3b84c463de85a96a83ba221d7752e96879bd9955f3b \
    "https://moddbcdn.vintagestory.at/FromGoldenCombs-1.22_c354c354291c59cabd3d5052c5270d46.zip?dl=FromGoldenCombs-1.22-v2.1.0.zip" \
    /opt/vintagestory-mods/FromGoldenCombs-1.22-v2.1.0.zip

# Player Corpse (Azu Modded) 1.16.0: https://mods.vintagestory.at/playercorpseforkedazu
# Players need it too. A maintained 1.22 fork of PlayerCorpse; never add the
# original or another fork alongside it ("Assembly with same name is already
# loaded"). 1.16.1 is for the 1.23 pre-release. Admins can recover items
# with /returnthings.
ADD --chmod=0644 --checksum=sha256:6d840eef57369ceca6663017e438d3a340ab9a5b0269573f62766db6f75ac66f \
    "https://moddbcdn.vintagestory.at/playercorpseforkedaz_3aba8ac6be091314f2122b085055a80e.zip?dl=playercorpseforkedazu_1.16.0.zip" \
    /opt/vintagestory-mods/playercorpseforkedazu_1.16.0.zip

# Alchemy 2.1.25: https://mods.vintagestory.at/alchemy
# Players need it too. The page's recommended release for 1.22.x; 2.2.0
# (release candidates so far) will also need the Effectlib mod. Config:
# alchemy.json in ModConfig.
ADD --chmod=0644 --checksum=sha256:9101a3b263171e809fcc5aaedaabb72a87200bc382df5096235748b10d9dd8c8 \
    "https://moddbcdn.vintagestory.at/alchemy_2.1.25_1e0988acd2f56d4624cd46f34d85778c.zip?dl=alchemy_2.1.25.zip" \
    /opt/vintagestory-mods/alchemy_2.1.25.zip

# The next four were suggested by Alchemy's page, for herbs and storage.

# NDL ExpandedGrowth (Flower Growth Module) 2.6.2: https://mods.vintagestory.at/show/mod/33677
# Players need it too. Propagation hives grow flowers nearby (soil flowers
# need farmland). Config: ModConfig/NDLExpandedGrowth/.
ADD --chmod=0644 --checksum=sha256:f3d0f498b84d5a5f8aac78ab257a88052195abd989185016309248c6ba36b6f9 \
    "https://moddbcdn.vintagestory.at/ndlflowergrowth_2.6._e046591bd93d5bca253787d005bd1a38.zip?dl=ndlflowergrowth_2.6.2.zip" \
    /opt/vintagestory-mods/ndlflowergrowth_2.6.2.zip

# NDL ExpandedGrowth (Mushroom Growth Module) 2.4.4: https://mods.vintagestory.at/ndlexpandedgrowthmushrooms
# Players need it too. Mushroom troughs and spores. Known open report on 1.22.7
# dedicated servers: a repeating NullReferenceException in spored troughs
# (GrowIntoFinalBlock) can pile up until the server's error limit stops it.
# First suspect if the server stops with many trough errors.
ADD --chmod=0644 --checksum=sha256:8a09256075c75a96524a5f19e247b51c405cda91ba8b2345854acc5965c6d16f \
    "https://moddbcdn.vintagestory.at/ndlmushroomgrowth_2._515641903c96d1532de28522a4f3a21d.zip?dl=ndlmushroomgrowth_2.4.4.zip" \
    /opt/vintagestory-mods/ndlmushroomgrowth_2.4.4.zip

# Sickle [Mold Update] 1.1.0: https://mods.vintagestory.at/show/mod/79152
# Players need it too. Sickles (copper+, cast or smithed) for wild crops,
# reeds, flowers and mushrooms; not berries. JSON content only.
ADD --chmod=0644 --checksum=sha256:0159697aa5a0baae7e1ef30330331bbac37bd97583b65149f7a14617c8ecf94e \
    "https://moddbcdn.vintagestory.at/sickle-1.1.0_29ad0bbf0ff3ca28563f3f5587df682a.zip?dl=sickle-1.1.0.zip" \
    /opt/vintagestory-mods/sickle-1.1.0.zip

# Shelf Obsessed 2.2.2: https://mods.vintagestory.at/shelfobsessed
# Players need it too. More items fit on shelves and racks. Never add Shelfish
# alongside it; empty shelves before updating it.
ADD --chmod=0644 --checksum=sha256:c63a03bf916863aeface902ea862a0cb15290e1399a482921b8f23a43bb753de \
    "https://moddbcdn.vintagestory.at/shelfobsessed_v2.2.2_3f822ccbd5478949f51f5897fb5815dd.zip?dl=shelfobsessed_v2.2.2.zip" \
    /opt/vintagestory-mods/shelfobsessed_v2.2.2.zip

# Visible Ores And Minerals 1.4.3: https://mods.vintagestory.at/visibleoresandminerals
# Players need it too. Ore blocks show 3D ore bits. Visual only (shapes and
# patches, no worldgen), so it can be added to an existing world. Chosen over
# Juicy Ores, whose last release only covers 1.22 pre-releases.
ADD --chmod=0644 --checksum=sha256:f6c05081211c0eacce21d90965625961bcb63c7cb434b427c720bb39f30b95f5 \
    "https://moddbcdn.vintagestory.at/visible-ores-and-min_b56b8485b7f4c5c990f81c728bf7f9a7.zip?dl=visible-ores-and-minerals-v1_4_3.zip" \
    /opt/vintagestory-mods/visible-ores-and-minerals-v1_4_3.zip

# --- runtime ------------------------------------------------------------------
FROM ${DOTNET_RUNTIME}

ARG VS_VERSION=1.22.7
LABEL org.opencontainers.image.title="vintagestory-server" \
      org.opencontainers.image.version="${VS_VERSION}" \
      org.opencontainers.image.source="https://github.com/timothyfbowen/tfb-infra"

COPY --from=fetch /opt/vintagestory /opt/vintagestory
# Not the install's Mods/ folder, which is reserved for the base game.
COPY --from=mods /opt/vintagestory-mods /opt/vintagestory-mods
COPY world.json server.json /opt/vintagestory-config/
COPY --chmod=0755 entrypoint.sh /usr/local/bin/entrypoint.sh
COPY --chmod=0755 vs-console /usr/local/bin/vs-console
COPY --chmod=0755 vs-healthcheck /usr/local/bin/vs-healthcheck

# /data holds the world, config, logs and mods; mount a persistent disk here.
# 1654 is the non-root "app" user in Microsoft's .NET images; a persistent
# disk mounted at /data must be owned by this UID.
RUN mkdir -p /data /run/vs && chown 1654:1654 /data /run/vs

USER 1654
WORKDIR /opt/vintagestory
VOLUME ["/data"]
EXPOSE 42420/tcp 42420/udp

# "Ready" means this boot's log says the server accepts players (see
# vs-healthcheck). World generation on first boot can take minutes, hence the
# long start period.
HEALTHCHECK --interval=10s --timeout=5s --start-period=10m --retries=3 \
  CMD ["vs-healthcheck"]

# Saving a large world can take a while: run with a generous stop timeout,
# e.g. `docker stop -t 120`, so the graceful /stop can finish.
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
