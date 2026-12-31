#!/usr/bin/env bash
# PS5-Kraken-Pi — USB auto-mount and game scanner
# Called by udev rule when a USB drive is plugged in
set -euo pipefail

ACTION="${1:-add}"
DEVICE="${2:-}"
MOUNT_BASE="/media/ps5kraken"
SCAN_DIR="$MOUNT_BASE"
STATE_FILE="/tmp/ps5-usb-games.json"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] USB: $*" >> /var/log/ps5-kraken-update.log; }

if [ "$ACTION" = "add" ] && [ -n "$DEVICE" ]; then
    MOUNT_POINT="$MOUNT_BASE/$(basename "$DEVICE")"
    mkdir -p "$MOUNT_POINT"

    # Try mounting (FAT32, exFAT, NTFS)
    if ! mount "$DEVICE" "$MOUNT_POINT" 2>/dev/null; then
        rmdir "$MOUNT_POINT" 2>/dev/null || true
        log "Failed to mount $DEVICE"
        exit 0
    fi
    log "Mounted $DEVICE at $MOUNT_POINT"

    # Scan for game files
    python3 -I /opt/ps5-kraken/scripts/scan-usb-games.py "$MOUNT_POINT" > "$STATE_FILE"
    log "Scanned $MOUNT_POINT for games"

elif [ "$ACTION" = "remove" ] && [ -n "$DEVICE" ]; then
    MOUNT_POINT="$MOUNT_BASE/$(basename "$DEVICE")"
    umount "$MOUNT_POINT" 2>/dev/null || true
    rmdir "$MOUNT_POINT" 2>/dev/null || true
    # Clear state if no more USB drives
    if [ -z "$(ls -A "$MOUNT_BASE" 2>/dev/null)" ]; then
        echo '{"games":[]}' > "$STATE_FILE"
    else
        python3 -I /opt/ps5-kraken/scripts/scan-usb-games.py "$MOUNT_BASE" > "$STATE_FILE"
    fi
    log "Removed $DEVICE"
fi
