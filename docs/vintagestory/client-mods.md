# Mods players need

Some of the server's mods have to be installed in each player's game too.
Players need **exactly the server's versions**: a different version can
stop you from joining.

## Installing

**Install them by hand.** When you join without the mods, the game offers
to download them, but with this server that crashed the game for the first
player, so don't rely on it.

1. Get the mods: on the site's gamers panel, press **Download** for the
   bundle (`vintagestory-client-mods.zip`: every mod players need, exact
   versions, and install steps). The panel lists what's in it, with a link
   to each mod's page. Unzip it.
2. Put each mod's `.zip` file, unopened, into your game's `Mods` folder:
   - Windows: `%appdata%\VintagestoryData\Mods`
   - macOS: `~/Library/Application Support/VintagestoryData/Mods`
   - Linux: `~/.config/VintagestoryData/Mods`

   The game's *Mod Manager* screen has a button that opens this folder.
3. Remove any other version of the same mod from that folder, and anything
   a failed automatic download left behind, then start the game and join.

When the server's mods change, the bundle changes with them: download it
again.

## For maintainers

A mod belongs in the bundle when its `modinfo.json` doesn't set
`"requiredOnClient": false` or `"side": "server"` (the game's default is
required). `docker/vintagestory/moddb-release.sh` shows this when adding a
mod, and the [mod list](README.md#mods) records it.

After any change to the Dockerfile's mods stage, once it's deployed,
rebuild and upload the bundle:

```sh
docker/vintagestory/client-mods-bundle.sh --upload [output.zip]
```

It downloads every mod pinned in the Dockerfile, checks each against its
SHA-256, leaves out server-only mods and adds install steps. Next to the zip
it writes `client-mods.json`, the manifest the panel lists: the game
version, the zip's size and SHA-256, and each mod's name and version (from
its `modinfo.json`) and ModDB page (from the `# <name> <version>: <url>`
comment above its `ADD` line). `--upload` copies the zip, then the
manifest, to the private bundle bucket (`live/tfblog`'s
`client_mods_bucket` output) as `vintagestory/vintagestory-client-mods.zip`
and `vintagestory/client-mods.json`, with your own gcloud login. The panel
picks up the new list within about 5 minutes.

The site never makes the bucket public: its Download button hands the
player a signed link to the zip that works for 5 minutes. The bundle
redistributes other people's mods, so it's only for this server's players.
