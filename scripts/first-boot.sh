#!/usr/bin/env bash
# PS5-Kraken-Pi — first-boot auto-setup
# This runs once on the Pi's first boot via systemd, then disables itself.
# It clones the repo (or uses pre-copied files) and runs setup.sh.
set -euo pipefail

LOG="/var/log/ps5-kraken-firstboot.log"
INSTALL_DIR="/opt/ps5-kraken"
REPO_URL="https://github.com/sg-carlyon/PS5-Kraken-Pi.git"
BRANCH="main"
MARKER="/opt/ps5-kraken/.first-boot-done"

exec > >(tee -a "$LOG") 2>&1

echo "========================================"
echo "PS5-Kraken-Pi First Boot Setup"
echo "$(date)"
echo "========================================"

# Already ran?
if [ -f "$MARKER" ]; then
    echo "First boot already completed. Disabling service."
    systemctl disable ps5-kraken-firstboot.service 2>/dev/null || true
    exit 0
fi

# Wait for network (up to 60s)
echo "Waiting for network..."
for i in $(seq 1 30); do
    if ping -c1 -W2 github.com &>/dev/null; then
        echo "Network is up"
        break
    fi
    sleep 2
done

# Install git if missing
if ! command -v git &>/dev/null; then
    echo "Installing git..."
    apt-get update -qq
    apt-get install -y -qq git > /dev/null 2>&1
fi

# Clone or update the repo
if [ -d "$INSTALL_DIR/.git" ]; then
    echo "Repo already exists at $INSTALL_DIR, pulling latest..."
    cd "$INSTALL_DIR"
    git pull --ff-only origin "$BRANCH" || true
elif [ -d "$INSTALL_DIR/setup.sh" ] || [ -f "$INSTALL_DIR/setup.sh" ]; then
    echo "Pre-copied files found at $INSTALL_DIR"
    cd "$INSTALL_DIR"
    if [ ! -d .git ]; then
        git init
        git remote add origin "$REPO_URL"
        git fetch origin "$BRANCH"
        git reset --hard "origin/$BRANCH"
    fi
else
    echo "Cloning $REPO_URL..."
    git clone -b "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
fi

cd "$INSTALL_DIR"

# Run setup non-interactively (auto-accept static IP, skip WireGuard prompt)
echo "Running setup.sh..."
# Pipe 'n' for WireGuard prompt, accept default static IP
echo -e "y\n\n\nn" | bash setup.sh || {
    echo "setup.sh failed with exit code $?"
    echo "Check $LOG for details"
    exit 1
}

# Mark done
touch "$MARKER"
echo "$(date)" >> "$MARKER"

# Disable this service so it doesn't run again
systemctl disable ps5-kraken-firstboot.service 2>/dev/null || true

echo ""
echo "========================================"
echo "First boot setup complete!"
echo "Dashboard should be running on port 8080"
echo "========================================"
