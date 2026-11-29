# Mods players need

Some of the server's mods have to be installed in each player's game too.
Players need **exactly these versions**: a different version can stop you
from joining.

| Mod | Version | Download |
|---|---|---|
| Alchemy | 2.1.25 | [mods.vintagestory.at/alchemy](https://mods.vintagestory.at/alchemy) (`alchemy_2.1.25.zip`). Not a 2.2.0 release candidate |
| BetterRuins | 0.6.5 | [mods.vintagestory.at/betterruins](https://mods.vintagestory.at/betterruins) (`BetterRuinsv0.6.5.zip`) |
| From Golden Combs | 2.1.0 | [mods.vintagestory.at/fromgoldencombs](https://mods.vintagestory.at/fromgoldencombs) (`FromGoldenCombs-1.22-v2.1.0.zip`) |
| NDL ExpandedGrowth (Flower Growth Module) | 2.6.2 | [mods.vintagestory.at/show/mod/33677](https://mods.vintagestory.at/show/mod/33677) (`ndlflowergrowth_2.6.2.zip`) |
| NDL ExpandedGrowth (Mushroom Growth Module) | 2.4.4 | [mods.vintagestory.at/ndlexpandedgrowthmushrooms](https://mods.vintagestory.at/ndlexpandedgrowthmushrooms) (`ndlmushroomgrowth_2.4.4.zip`) |
| Player Corpse (Azu Modded) | 1.16.0 | [mods.vintagestory.at/playercorpseforkedazu](https://mods.vintagestory.at/playercorpseforkedazu) (`playercorpseforkedazu_1.16.0.zip`). Not the newest file: 1.16.1 is for the next game version |
| Shelf Obsessed | 2.2.2 | [mods.vintagestory.at/shelfobsessed](https://mods.vintagestory.at/shelfobsessed) (`shelfobsessed_v2.2.2.zip`). Don't also install Shelfish |
| Sickle [Mold Update] | 1.1.0 | [mods.vintagestory.at/show/mod/79152](https://mods.vintagestory.at/show/mod/79152) (`sickle-1.1.0.zip`) |
| Visible Ores And Minerals | 1.4.3 | [mods.vintagestory.at/visibleoresandminerals](https://mods.vintagestory.at/visibleoresandminerals) (`visible-ores-and-minerals-v1_4_3.zip`) |
| Algernon's Watersheds | 7.0.6 | [mods.vintagestory.at/algernonswatersheds](https://mods.vintagestory.at/algernonswatersheds) (`watersheds_7.0.6.zip`) |

Players don't need the server's other mod, Terra Prety. It only shapes the
world on the server.

## Installing

**Usually automatic:** when you join a server whose mods you don't have,
the game offers to download them from the ModDB. Accept, let it restart,
and join again. (Not yet confirmed with this server: if the first player to
join sees it work, delete this note.)

**By hand**, if the automatic download doesn't work:

1. Download the exact version from the links above (the *Files* tab on
   each mod page lists older versions).
2. Put the `.zip` file, unopened, into your game's `Mods` folder:
   - Windows: `%appdata%\VintagestoryData\Mods`
   - macOS: `~/Library/Application Support/VintagestoryData/Mods`
   - Linux: `~/.config/VintagestoryData/Mods`

   The game's *Mod Manager* screen has a button that opens this folder.
3. Remove any other version of the same mod from that folder, then start
   the game and join.

When the server's mods change, this page changes with them.

## For maintainers

A mod belongs here when its `modinfo.json` doesn't set
`"requiredOnClient": false` (the game's default is `true`).
`docker/vintagestory/moddb-release.sh` shows this when adding a mod. Keep
this table in the same PR as any change to the Dockerfile's mods stage. The
full mod list is in [README.md](README.md#mods).
