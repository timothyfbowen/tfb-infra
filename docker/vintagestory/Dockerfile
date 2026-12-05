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

# Terra Prety 7.11.2-pre.1: https://mods.vintagestory.at/terraprety
# Server only. A pre-release, but the only release tagged for 1.22.7 (7.11.1
# stops at 1.22.6); the author found it generates seeds identically to 7.11.1.
# Built to be used with Watersheds.
ADD --chmod=0644 --checksum=sha256:d61da54a3c2bbfae7fd7b5ab2aa88c53566f3c4222a980870b63aa3581d515a2 \
    "https://moddbcdn.vintagestory.at/TerraPrety_7.11.2-pr_465fd46886f53fa886335e34690035ca.zip?dl=TerraPrety_7.11.2-pre.1.zip" \
    /opt/vintagestory-mods/TerraPrety_7.11.2-pre.1.zip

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

# The rest were added with the second world (2026-12-04), from the players'
# chosen mod list. Every file matched the ModDB's for its version.

# Aldi's Classes 2.4.5: https://mods.vintagestory.at/aldiclasses
# Players need it too. Character classes. Needs Expanded Matter.
ADD --chmod=0644 --checksum=sha256:afbd4d40fbf33e32bec17a38e4848a67b1c24895d57c6152228254873ba29628 \
    "https://moddbcdn.vintagestory.at/aldiclasses2.4.5_09e8d7a934bbbc07c1136615d1c14d2f.zip?dl=aldiclasses2.4.5.zip" \
    /opt/vintagestory-mods/aldiclasses2.4.5.zip

# Attribute Rendering Library 3.2.0: https://mods.vintagestory.at/attributerenderinglibrary
# Players need it too. Library for attribute-based variants; Notice Board
# needs it.
ADD --chmod=0644 --checksum=sha256:9665cb8e1e6c8f546168615431a704722cda4a8f016070869e093e2128cc71aa \
    "https://moddbcdn.vintagestory.at/AttributeRenderingLi_117a8fe384afa5aaba82adbad4b40bd4.zip?dl=AttributeRenderingLibrary-v3.2.0.zip" \
    /opt/vintagestory-mods/AttributeRenderingLibrary-v3.2.0.zip

# BedSpawn 1.7.1: https://mods.vintagestory.at/bedspawn
# Players need it too. Sleeping in a bed sets your return point. Tagged only
# up to 1.22.3.
# The API resolves the alias "bedspawn" to another mod: this is mod 2247.
ADD --chmod=0644 --checksum=sha256:1e1768eb60b5ef105822017547a22f9f1dacaf51cecfcfbb87447acd181a59ef \
    "https://moddbcdn.vintagestory.at/bedspawnv2_1.7.1_f2d9bae392c4b8e615eaab23c841b4d7.zip?dl=bedspawnv2_1.7.1.zip" \
    /opt/vintagestory-mods/bedspawnv2_1.7.1.zip

# Butchering 1.14.3: https://mods.vintagestory.at/butchering
# Players need it too. Butchering animals takes more steps and yields more.
ADD --chmod=0644 --checksum=sha256:8332a390c42677ab4376e8817ef93e8835b3f074e9cd3fe534ff32a8d5508862 \
    "https://moddbcdn.vintagestory.at/butchering_1.14.3_c4cd6ad9c6aadc28cf09a25574cd2c88.zip?dl=butchering_1.14.3.zip" \
    /opt/vintagestory-mods/butchering_1.14.3.zip

# QP's Chisel Tools 1.17.9: https://mods.vintagestory.at/chiseltools
# Players need it too. Tools for chiseling in survival.
ADD --chmod=0644 --checksum=sha256:8d5d40b66f332f5c1d14d868fce67bdf5f76a95a9aa5185f8389c23539d90fe1 \
    "https://moddbcdn.vintagestory.at/ChiselTools1.17.9_70ca85b5daafc9f37c539a28d1cdf7c7.zip?dl=ChiselTools1.17.9.zip" \
    /opt/vintagestory-mods/ChiselTools1.17.9.zip

# CommonLib-Forked 2.8.1: https://mods.vintagestory.at/commonlibforked
# Players need it too. Library; Stone Quarry Forked needs it. Tagged only for
# 1.22.0.
ADD --chmod=0644 --checksum=sha256:0ccc5ad24632cb67de0fe2dc3f34beba446e9dbbc1846c46749bb0e4550e13bb \
    "https://moddbcdn.vintagestory.at/CommonLibForked_VS1._6bc80fddcbdaa85d0799ddf471285b87.zip?dl=CommonLibForked_VS1.22.0_net10_v2.8.1.zip" \
    /opt/vintagestory-mods/CommonLibForked_VS1.22.0_net10_v2.8.1.zip

# Expanded Matter 3.8.3: https://mods.vintagestory.at/em
# Players need it too. Library of ore, material and item variants; Aldi's
# Classes needs it.
ADD --chmod=0644 --checksum=sha256:47af295647dfb2d6198b30265198c893935efb23893a6aed8d93c0ae6e0bfb45 \
    "https://moddbcdn.vintagestory.at/expanded_matter-3.8._319d7fe30d97b2f30a5e26ec06dfdecb.zip?dl=expanded_matter-3.8.3.zip" \
    /opt/vintagestory-mods/expanded_matter-3.8.3.zip

# Salty´s Falling Trees 0.5.2: https://mods.vintagestory.at/fallingtrees
# Players need it too. Chopped trees fall physically. Tagged only up to 1.22.2.
# The API resolves the alias "fallingtrees" to another mod: this is mod 4957.
ADD --chmod=0644 --checksum=sha256:6feeb6d903d55189c9a7a51d978e852c732b052ea4d1ec30d3de005bea31fae3 \
    "https://moddbcdn.vintagestory.at/FallingTree_0.5.2_e57e8668445cea90c81b44ed8dc7964b.zip?dl=FallingTree_0.5.2.zip" \
    /opt/vintagestory-mods/FallingTree_0.5.2.zip

# Firepits Show Fuel 2.0.2: https://mods.vintagestory.at/show/mod/38034
# Players need it too. Firepits show the fuel they're burning.
ADD --chmod=0644 --checksum=sha256:75433249b8c2fdaaa477b1707241221b078bae60f015fa6968437754e41f57d5 \
    "https://moddbcdn.vintagestory.at/firepitsshowfuel_2.0_5a9208b95f0a88b1fe505f1e000cc4d7.zip?dl=firepitsshowfuel_2.0.2.zip" \
    /opt/vintagestory-mods/firepitsshowfuel_2.0.2.zip

# Food Shelves 3.1.1: https://mods.vintagestory.at/foodshelves
# Players need it too. Shelves and storage for food.
ADD --chmod=0644 --checksum=sha256:83c113311d104b055677ec5baa3ba70d051a48ff94f3f72bb86023749d38f188 \
    "https://moddbcdn.vintagestory.at/foodshelves_3.1.1_5c1c28ff3ab4a4d25829d5403d10c4f9.zip?dl=foodshelves_3.1.1.zip" \
    /opt/vintagestory-mods/foodshelves_3.1.1.zip

# Herbarium 1.4.4: https://mods.vintagestory.at/herbarium
# Players need it too. Plant library; Wildcraft: Fruits and Nuts needs it.
ADD --chmod=0644 --checksum=sha256:afd70a14d92f0c76d602f7409eba64e8aa9019ff5aae98db48793fab71ca59b7 \
    "https://moddbcdn.vintagestory.at/herbarium_1.4.4_6c770611f8b76c7bee9bdeb89e56ff0b.zip?dl=herbarium_1.4.4.zip" \
    /opt/vintagestory-mods/herbarium_1.4.4.zip

# Millwright 1.3.5: https://mods.vintagestory.at/millwright
# Players need it too. Better windmills, rotors, axles and brakes.
ADD --chmod=0644 --checksum=sha256:ec08fee9ef72d9046ebf1a103f06cf5cbc416c88e99740b6eea9066c14cf11b4 \
    "https://moddbcdn.vintagestory.at/millwright_1.3.5_cc0882cec1095424598612b914fcf06c.zip?dl=millwright_1.3.5.zip" \
    /opt/vintagestory-mods/millwright_1.3.5.zip

# Kanahaku`s  (Not Only) Spear Expansion 0.4.1: https://mods.vintagestory.at/show/mod/11264
# Players need it too. Spears, pikes and other vanilla-style weapons.
ADD --chmod=0644 --checksum=sha256:27286b4687abf9ca931ca108897d7f0198550f1047f14b890d4294e1fba5a399 \
    "https://moddbcdn.vintagestory.at/Not_OnlySpear_Expant_6186ff10dab2289f5f7d6cad24ede749.zip?dl=Not_OnlySpear_Expantion_by_Kanahaku-v.0.4.1.zip" \
    /opt/vintagestory-mods/Not_OnlySpear_Expantion_by_Kanahaku-v.0.4.1.zip

# Notice Board 3.0.5: https://mods.vintagestory.at/noticeboard
# Players need it too. Notice boards to post and read notes. Needs Attribute
# Rendering Library.
ADD --chmod=0644 --checksum=sha256:c61a5f6bc193873cc682039ea51646e0e8f1f7a576a347afa92253b627e18286 \
    "https://moddbcdn.vintagestory.at/NoticeBoard_3.0.5_52113cf0354948432b7cf2a6c1a7737c.zip?dl=NoticeBoard_3.0.5.zip" \
    /opt/vintagestory-mods/NoticeBoard_3.0.5.zip

# Overhaul lib legacy compatibility 1.2.17: https://mods.vintagestory.at/overhaulliblegacycompat
# Players need it too. Compatibility library (firearms, crossbows, Combat
# Overhaul).
ADD --chmod=0644 --checksum=sha256:ff2ffa8514825c4a6a681d28565cef4b0c60252acfb574dc6349d870afeee4fa \
    "https://moddbcdn.vintagestory.at/overhaulliblegacycom_93f98de36b374f5e5a7d14d10e27c4b8.zip?dl=overhaulliblegacycompat_1.2.17.zip" \
    /opt/vintagestory-mods/overhaulliblegacycompat_1.2.17.zip

# Primitive Survival 5.1.4: https://mods.vintagestory.at/primitivesurvival
# Players need it too. Fishing, trapping, irrigation, smokers and more.
ADD --chmod=0644 --checksum=sha256:9a107b107dada0f12e423533222c6541874fb646d0e263f75c211e37a28fa379 \
    "https://moddbcdn.vintagestory.at/primitivesurvival_5._a0ef978b2245e69738d3d13f55abbf68.zip?dl=primitivesurvival_5.1.4.zip" \
    /opt/vintagestory-mods/primitivesurvival_5.1.4.zip

# Rivers 5.0.3: https://mods.vintagestory.at/rivers
# Players need it too. Worldgen: large flowing rivers out to the ocean. Works
# with Terra Prety only alongside Watersheds (both mods' pages); Watersheds
# 7.0.6 fixed river mouths with both. Tagged only for 1.22.6. Worldgen mods
# go in on a new world only.
ADD --chmod=0644 --checksum=sha256:2138a6a07283d1e7ba4647d52f980acd479b227619b67068b5527c9c872f373f \
    "https://moddbcdn.vintagestory.at/rivers_5.0.3_44efe199ddabe726b47a9fddde48c278.zip?dl=rivers_5.0.3.zip" \
    /opt/vintagestory-mods/rivers_5.0.3.zip

# Shipwright 1.5.1: https://mods.vintagestory.at/shipwright
# Players need it too. Sailed and rowed boats.
ADD --chmod=0644 --checksum=sha256:38e426f197553e272efe7e63e5850722f125e0b5a08081359eb841386b1e1736 \
    "https://moddbcdn.vintagestory.at/shipwright_1.5.1_bcdbee9834481e92d58ac1d17107c4e2.zip?dl=shipwright_1.5.1.zip" \
    /opt/vintagestory-mods/shipwright_1.5.1.zip

# Stone Quarry: Forked 3.5.3: https://mods.vintagestory.at/show/mod/47429
# Players need it too. Quarries that yield stone slabs. Needs CommonLib-Forked.
# Tagged only up to 1.22.3.
ADD --chmod=0644 --checksum=sha256:fc6b104001c4be2a0982c2bf070fa168fd328d1d989c42a11c615cc3e22c758e \
    "https://moddbcdn.vintagestory.at/StoneQuarryForked_1a28d7d7ec8dc48b09c529f1391573f7.zip?dl=StoneQuarryForked.zip" \
    /opt/vintagestory-mods/StoneQuarryForked.zip

# Tankards, Goblets and More! 1.4.4: https://mods.vintagestory.at/tankardsandgoblets
# Players need it too. Tankards, goblets and other drinking vessels.
ADD --chmod=0644 --checksum=sha256:95a4d123250f45b5c3fac4a7fbac278a2f8f7e16867f02a0d355616ea1c4a421 \
    "https://moddbcdn.vintagestory.at/TankardsandGoblets_v_2d84bb54f2177e59c5429f0c992a1f65.zip?dl=TankardsandGoblets_v1.4.4.zip" \
    /opt/vintagestory-mods/TankardsandGoblets_v1.4.4.zip

# VS Roofing Mod 2.1.2: https://mods.vintagestory.at/vsroofing
# Players need it too. Gridless roof building.
ADD --chmod=0644 --checksum=sha256:afa29374f4136139ab48e724a89ad071f0ffc7a3f523815c1b64aa2fca8bce56 \
    "https://moddbcdn.vintagestory.at/vsroofing_2.1.2_5cfd4687432751511835aceb3cb14f74.zip?dl=vsroofing_2.1.2.zip" \
    /opt/vintagestory-mods/vsroofing_2.1.2.zip

# Wildcraft: Fruits and Nuts 1.5.0: https://mods.vintagestory.at/wildcraftfruit
# Players need it too. Over 200 fruit, berry and nut plants. Needs Herbarium.
ADD --chmod=0644 --checksum=sha256:39c57217590672965a2f4b224f7420e5f2be0e9394757415d86d48c3cc881f4f \
    "https://moddbcdn.vintagestory.at/wildcraftfruit_1.5.0_08d4979104a2b23937d4e6d402288187.zip?dl=wildcraftfruit_1.5.0.zip" \
    /opt/vintagestory-mods/wildcraftfruit_1.5.0.zip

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
