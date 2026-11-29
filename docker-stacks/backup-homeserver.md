Backing up `/opt/stacks/homeserver` cleanly requires stopping the containers briefly (or snapshotting) so SQLite databases like Jellyfin's `library.db` and `jellyfin.db` don't get archived mid-write in a corrupted state, then archiving the entire stack directory (`docker-compose.yml`, `.env` files, and `./jellyfin/config`) to `/run/media/daniel/Andromeda/Backups/docker-servers`.

Save this script to `/usr/local/bin/backup-homeserver.sh`:

```bash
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
    -cpf "$BACKUP_ROOT/$ARCHIVE_NAME" \
    -C /opt/stacks \
    homeserver

# 5. Prune old backups, keeping the newest $KEEP_COUNT
echo "Pruning backups older than the newest $KEEP_COUNT..."
ls -1t "$BACKUP_ROOT"/homeserver_*.tar.zst 2>/dev/null | tail -n +$((KEEP_COUNT + 1)) | xargs -r rm -f

echo "Backup complete: $BACKUP_ROOT/$ARCHIVE_NAME ($(du -h "$BACKUP_ROOT/$ARCHIVE_NAME" | cut -f1))"

```

### Deploy and Test

1. **Install and make executable:**
```bash
sudo nano /usr/local/bin/backup-homeserver.sh
sudo chmod +x /usr/local/bin/backup-homeserver.sh

```


*(Ensure `zstd` is installed: `sudo apt install -y zstd`.)*
*Verification:* `ls -l /usr/local/bin/backup-homeserver.sh` shows `-rwxr-xr-x` permissions.
2. **Run a live test backup:**
```bash
sudo /usr/local/bin/backup-homeserver.sh

```


*Verification:* Containers stop, a `.tar.zst` archive appears in `/run/media/daniel/Andromeda/Backups/docker-servers`, and `sudo docker compose -f /opt/stacks/homeserver/docker-compose.yml ps` shows all containers back up and running.

### Disaster Recovery (When Everything Burns Down)

On a fresh OS install with Docker installed and your media drives (`/mnt/alpha`, `/mnt/beta`, `/home/daniel/...`) mounted at the same paths:

```bash
sudo mkdir -p /opt/stacks
sudo tar --zstd -xpf /run/media/daniel/Andromeda/Backups/docker-servers/homeserver_YYYY-MM-DD_HH-MM-SS.tar.zst -C /opt/stacks
sudo docker compose -f /opt/stacks/homeserver/docker-compose.yml up -d

```

## Adding progress display

Yes. Adding `-v` (or `--verbose`) prints each archived file path to stdout as `tar` processes it.

Because your script's `cleanup` trap runs `docker compose ... up -d` on `EXIT`, printing `-v` to stdout works cleanly without breaking the archive (the archive goes to `-f "$BACKUP_ROOT/$ARCHIVE_NAME"`, while `-v` output goes to stdout).

Update the `tar` command in `/usr/local/bin/backup-homeserver.sh` to include `-v` (e.g., `-cvpf`):

```bash
tar --zstd \
    --exclude="jellyfin/cache/*" \
    -cvpf "$BACKUP_ROOT/$ARCHIVE_NAME" \
    -C /opt/stacks \
    homeserver

```

Note that large metadata/config files or thousands of small Jellyfin cache/config files can still pause briefly on a single large file or scroll fast—if you want a live byte/throughput progress bar instead of file lists, pipe `tar --zstd --exclude="jellyfin/cache/*" -cf - -C /opt/stacks homeserver | pv > "$BACKUP_ROOT/$ARCHIVE_NAME"` (requires `pv`).

1. **Edit the script:** Add `v` to `-cpf` so it reads `-cvpf` in `/usr/local/bin/backup-homeserver.sh`.
*Verification:* `grep -n "cvpf" /usr/local/bin/backup-homeserver.sh` shows the updated `tar` line.
2. **Run a test backup:** Execute `sudo /usr/local/bin/backup-homeserver.sh` in your terminal.
*Verification:* File paths scroll down the terminal while the archive builds instead of sitting on a blank line.

---

To see live transfer speed, elapsed time, and a percentage bar in `/usr/local/bin/backup-homeserver.sh`, pass the uncompressed byte size of `/opt/stacks/homeserver` (`du -sb`) to `pv -s` and pipe the `tar` stream through `pv` before compressing with `zstd` and writing the archive file.

Because `pv` writes its progress meter to standard error (`stderr`), it will not corrupt the `.tar.zst` archive on standard output (`stdout`). Also, with `set -euo pipefail` enabled in your script, putting `tar` and `pv` in a pipeline means any failure in `tar` or `pv` is caught cleanly—just check `PIPESTATUS` if you want to be extra strict about exit codes.

1. **Install pv and verify:** 1 min.
Install `pv` if it is not already present on the host.

```bash
sudo apt update && sudo apt install -y pv

```

*Verification:* `pv --version` prints the installed `pv` version without a "command not found" error.


2. **Update the archive step in backup-homeserver.sh:** 2 min.
Replace the `tar --zstd ...` block in `/usr/local/bin/backup-homeserver.sh` with a byte-sized `pv` pipeline. Exclude `jellyfin/cache` in `du` as well so the percentage matches the actual bytes fed into `tar`.

```bash
SOURCE_SIZE="$(du -sb --exclude='homeserver/jellyfin/cache' /opt/stacks/homeserver | cut -f1)"

echo "Creating archive $BACKUP_ROOT/$ARCHIVE_NAME..."
tar --exclude="jellyfin/cache/*" -cf - -C /opt/stacks homeserver \
    | pv -s "$SOURCE_SIZE" \
    | zstd -T0 -q \
    > "$BACKUP_ROOT/$ARCHIVE_NAME"

```

If you prefer `tar --zstd` directly instead of piping to `zstd`, keep `pv -s "$SOURCE_SIZE"` right after `tar --zstd ... -cf -` (note that `pv` will then show raw/pre-`zstd` stream progress rather than post-compression bytes).
*Verification:* `grep -n "pv -s" /usr/local/bin/backup-homeserver.sh` shows the updated pipeline line.


3. **Run a test backup and watch the progress bar:** 1 min.
Execute the script and observe the live meter in your terminal.

```bash
sudo /usr/local/bin/backup-homeserver.sh

```

*Verification:* A live progress bar with percentage, transfer rate (such as `MiB/s`), and ETA updates on the terminal line while the `.tar.zst` file is written to `/run/media/daniel/Andromeda/Backups/docker-servers`.
