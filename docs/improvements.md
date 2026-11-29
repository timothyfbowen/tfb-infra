# Improvements

Features and fixes we've decided we want but haven't built yet. Each entry
says why, and what exists today.

## Vintage Story

### Manage "played" image tags from the web app

**Why:** the registry keeps a game server build forever once a world has
been played on it (`played-<build>` tags), because those builds are the
rollback points for a world. Over time that list only grows, and some of it
stops mattering, e.g. builds of a world that's been retired.

**Today:** the VM adds the tag automatically the first time a player
connects in a boot (`live/vintagestory/files/mark-played.sh`), using a
service account that may only create tags. Nothing ever removes one: that
takes `gcloud artifacts docker tags delete` by hand.

**Wanted:** in the Start/Stop web app, an admin page that lists builds with
their `played-*` tags (and which one the VM runs), and can add or remove the
tag. Removing it lets the registry's normal cleanup expire the build (30
days, unless it's one of the 10 newest). The web app's service account
would need tag create/delete on the `containers` repository only, never
image push or delete.

**Related gap:** a build that's deployed but never played isn't protected
by a `played-*` tag. That's fine while it's one of the 10 newest; the web
app could also tag a build when it's deployed.
