#!/usr/bin/env bash
# PS5-Kraken-Pi auto-update — called by systemd timer
set -euo pipefail

INSTALL_DIR="/opt/ps5-kraken"
LOG="/var/log/ps5-kraken-update.log"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }

cd "$INSTALL_DIR"

# Need a remote to pull from
if ! git remote get-url origin &>/dev/null; then
    log "No git remote configured, skipping update"
    exit 0
fi

# Fetch and check for changes
git fetch origin main --quiet 2>/dev/null || { log "Fetch failed (network?)"; exit 0; }

LOCAL=$(git rev-parse HEAD)
REMOTE=$(git rev-parse origin/main)

if [ "$LOCAL" = "$REMOTE" ]; then
    log "Up to date ($LOCAL)"
    exit 0
fi

log "Update available: $LOCAL → $REMOTE"

# Check which files changed
CHANGED=$(git diff --name-only "$LOCAL" "$REMOTE")
log "Changed files: $(echo "$CHANGED" | tr '\n' ' ')"

# Pull
git reset --hard origin/main >> "$LOG" 2>&1
log "Updated to $(git rev-parse --short HEAD)"

# Restart services if their files changed
RESTART_HOST=false
RESTART_DASH=false

echo "$CHANGED" | grep -qE '^(host\.py|scripts/|document/|certs/)' && RESTART_HOST=true
echo "$CHANGED" | grep -qE '^(dashboard\.py|artifacts/)' && RESTART_DASH=true

if $RESTART_HOST; then
    systemctl restart ps5-host
    log "Restarted ps5-host"
fi

if $RESTART_DASH; then
    systemctl restart ps5-dashboard
    log "Restarted ps5-dashboard"
fi

if ! $RESTART_HOST && ! $RESTART_DASH; then
    log "No service restart needed (docs/config only)"
fi

# Trim log to last 500 lines
tail -500 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
