#!/usr/bin/env bash
set -euo pipefail

STACK_DIR="/opt/stacks/homeserver"
BACKUP_ROOT="/run/media/daniel/Andromeda/Backups/docker-servers"
MOUNT_POINT="/run/media/daniel/Andromeda"
TIMESTAMP="$(date +%Y-%m-%d_%H-%M-%S)"
ARCHIVE_NAME="homeserver_${TIMESTAMP}.tar.zst"
KEEP_COUNT=7

# 1. Verify backup drive is mounted and writable
if ! mountpoint -q "$MOUNT_POINT"; then
    echo "ERROR: Backup drive is not mounted at $MOUNT_POINT. Aborting." >&2
    exit 1
fi

mkdir -p "$BACKUP_ROOT"

# 2. Ensure stack restarts even if tar fails
cleanup() {
    echo "Starting containers back up..."
    docker compose -f "$STACK_DIR/docker-compose.yml" up -d
}
trap cleanup EXIT

# 3. Stop containers cleanly so SQLite databases aren't locked/corrupted
echo "Stopping homeserver containers..."
docker compose -f "$STACK_DIR/docker-compose.yml" down

# 4. Archive stack configs + persistent data (skipping disposable Jellyfin cache)
echo "Creating archive $BACKUP_ROOT/$ARCHIVE_NAME..."
tar --zstd \
    --exclude="jellyfin/cache/*" \
    -cvpf "$BACKUP_ROOT/$ARCHIVE_NAME" \
    -C /opt/stacks \
    homeserver

# 5. Prune old backups, keeping the newest $KEEP_COUNT
echo "Pruning backups older than the newest $KEEP_COUNT..."
ls -1t "$BACKUP_ROOT"/homeserver_*.tar.zst 2>/dev/null | tail -n +$((KEEP_COUNT + 1)) | xargs -r rm -f

echo "Backup complete: $BACKUP_ROOT/$ARCHIVE_NAME ($(du -h "$BACKUP_ROOT/$ARCHIVE_NAME" | cut -f1))"
