#!/bin/sh
# Back up Vault's data volume before an update (compose-update.sh pre-update step).
#
#   vault-backup.sh
#
# Writes vault/backups/vault-<date>-<version>.tar.gz and keeps the newest 8.
# The data is encrypted by Vault itself; restoring it needs the same unseal key.
# To roll back: stop the container, extract the tarball into the volume, and pin
# the image to the version in the file name.
#
# Taken while Vault runs (stopping it would leave it down if the update then
# failed). Fine for a homelab with no writes at backup time.

set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PATH=/share/CACHEDEV1_DATA/.qpkg/container-station/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
VOLUME=homelab-vault-data
DEST="$ROOT/vault/backups"
KEEP=8

mkdir -p "$DEST"
version=$(docker exec homelab-vault vault version 2>/dev/null | sed -n 's/^Vault v\([^ ]*\).*/\1/p')
file="vault-$(date +%Y%m%d-%H%M%S)-${version:-unknown}.tar.gz"

docker run --rm -v "$VOLUME":/data:ro -v "$DEST":/backup alpine \
    tar czf "/backup/$file" -C /data .
[ -s "$DEST/$file" ] || { echo "backup $file is empty"; exit 1; }
echo "backup written: vault/backups/$file"

# Keep the newest $KEEP backups.
ls -1t "$DEST"/vault-*.tar.gz | tail -n +$((KEEP + 1)) | while read -r old; do
    rm -f "$old" && echo "removed old backup $(basename "$old")"
done
