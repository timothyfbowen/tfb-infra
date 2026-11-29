#!/bin/bash
# Mount the world disk at /mnt/disks/world, formatting it only if it has no
# filesystem at all (the very first boot).
set -euo pipefail

dev=/dev/disk/by-id/google-world
mnt=/mnt/disks/world

[[ -b "$dev" ]] || { echo "world disk $dev not attached" >&2; exit 1; }

prepare_data_dir() {
  # The container runs as UID 1654 (the .NET images' "app" user).
  mkdir -p "$mnt/data"
  chown 1654:1654 "$mnt/data"
}

# Already mounted (e.g. the service was restarted): fsck refuses a mounted
# disk, and there's nothing to format.
if mountpoint -q "$mnt"; then
  prepare_data_dir
  exit 0
fi

# blkid exits 2 only when it finds no filesystem signature. Any other failure
# must not lead to formatting a disk that holds the world.
set +e
blkid -p "$dev" >/dev/null
rc=$?
set -e
case "$rc" in
  0) ;;
  2)
    echo "No filesystem on $dev: formatting it (first boot)"
    mkfs.ext4 -m 0 -E lazy_itable_init=0,lazy_journal_init=0,discard "$dev"
    ;;
  *) echo "blkid failed on $dev (exit $rc)" >&2; exit 1 ;;
esac

# Exit codes below 4 mean "clean" or "errors corrected".
fsck.ext4 -p "$dev" || [[ $? -lt 4 ]]

mkdir -p "$mnt"
mount -o discard,defaults "$dev" "$mnt"
prepare_data_dir
