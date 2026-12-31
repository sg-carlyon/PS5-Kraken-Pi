#!/usr/bin/env bash
# PS5-Kraken-Pi — prepare an SD card for plug-and-play first boot
#
# Run this on your PC AFTER flashing Raspberry Pi OS Lite to the SD card.
# It mounts the card's rootfs and boot partitions, then:
#   1. Enables SSH
#   2. Writes the first-boot systemd service
#   3. Optionally pre-copies the repo so the Pi doesn't need internet on first boot
#
# Usage:
#   sudo bash scripts/prepare-sd.sh /dev/sdX
#   (where /dev/sdX is the SD card device — check with lsblk)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

if [ "$(id -u)" -ne 0 ]; then
    echo "Error: run as root (sudo bash scripts/prepare-sd.sh /dev/sdX)"
    exit 1
fi

DEVICE="${1:-}"
if [ -z "$DEVICE" ]; then
    echo "Usage: sudo bash scripts/prepare-sd.sh /dev/sdX"
    echo ""
    echo "Available block devices:"
    lsblk -d -o NAME,SIZE,TYPE,RM,MODEL | grep -E "disk.*1$|disk.*removable"
    echo ""
    echo "Pick the SD card device (usually /dev/sda or /dev/sdb)"
    exit 1
fi

# Detect partitions
BOOT_PART=""
ROOT_PART=""

# Raspberry Pi OS typically has 2 partitions: boot (FAT32) and rootfs (ext4)
if [ -b "${DEVICE}1" ]; then
    BOOT_PART="${DEVICE}1"
    ROOT_PART="${DEVICE}2"
elif [ -b "${DEVICE}p1" ]; then
    BOOT_PART="${DEVICE}p1"
    ROOT_PART="${DEVICE}p2"
else
    echo "Error: cannot find partitions on $DEVICE"
    echo "Make sure you've flashed Raspberry Pi OS first (use Raspberry Pi Imager)"
    exit 1
fi

if [ ! -b "$ROOT_PART" ]; then
    echo "Error: rootfs partition $ROOT_PART not found"
    echo "Flash Raspberry Pi OS to the SD card first"
    exit 1
fi

echo "=== PS5-Kraken-Pi SD Card Preparation ==="
echo "Device:    $DEVICE"
echo "Boot:      $BOOT_PART"
echo "Rootfs:    $ROOT_PART"
echo ""

# Mount partitions
BOOT_MNT=$(mktemp -d)
ROOT_MNT=$(mktemp -d)
trap "umount '$BOOT_MNT' 2>/dev/null; umount '$ROOT_MNT' 2>/dev/null; rmdir '$BOOT_MNT' '$ROOT_MNT' 2>/dev/null" EXIT

mount "$BOOT_PART" "$BOOT_MNT"
mount "$ROOT_PART" "$ROOT_MNT"

# Verify this is a Pi OS image
if [ ! -d "$ROOT_MNT/etc" ]; then
    echo "Error: $ROOT_PART doesn't look like a Linux rootfs"
    exit 1
fi
echo "Mounted OK"

# 1. Enable SSH
if [ ! -f "$BOOT_MNT/ssh" ] && [ ! -f "$BOOT_MNT/ssh.txt" ]; then
    touch "$BOOT_MNT/ssh"
    echo "SSH enabled"
else
    echo "SSH already enabled"
fi

# 2. Write the first-boot systemd service
SYSTEMD_DIR="$ROOT_MNT/etc/systemd/system"
mkdir -p "$SYSTEMD_DIR"

cat > "$SYSTEMD_DIR/ps5-kraken-firstboot.service" << 'SVCEOF'
[Unit]
Description=PS5 Kraken First Boot Setup
After=network-online.target
Wants=network-online.target
ConditionPathExists=!/opt/ps5-kraken/.first-boot-done

[Service]
Type=oneshot
ExecStart=/opt/ps5-kraken/scripts/first-boot.sh
TimeoutStartSec=600
StandardOutput=journal+console
StandardError=journal+console

[Install]
WantedBy=multi-user.target
SVCEOF

# Enable the service (create the symlink manually since we can't use systemctl on a mounted image)
mkdir -p "$ROOT_MNT/etc/systemd/system/multi-user.target.wants"
ln -sf /etc/systemd/system/ps5-kraken-firstboot.service \
    "$ROOT_MNT/etc/systemd/system/multi-user.target.wants/ps5-kraken-firstboot.service"

echo "First-boot service installed"

# 3. Pre-copy the repo so it works without internet on first boot
echo "Pre-copying PS5-Kraken-Pi to the SD card..."
DEST="$ROOT_MNT/opt/ps5-kraken"
mkdir -p "$DEST"
rsync -a --exclude='.git' --exclude='deploy/retroarch' "$SCRIPT_DIR/" "$DEST/"

# Initialize git so auto-update works later
cd "$DEST"
git init -q
git remote add origin https://github.com/sg-carlyon/PS5-Kraken-Pi.git 2>/dev/null || true
cd - > /dev/null

echo "Repo pre-copied to $DEST"

# Make scripts executable
chmod +x "$DEST/scripts/"*.sh "$DEST/scripts/"*.py 2>/dev/null || true
chmod +x "$DEST/setup.sh" 2>/dev/null || true

echo ""
echo "=== SD Card Ready ==="
echo ""
echo "What happens on first boot:"
echo "  1. Pi boots Raspberry Pi OS"
echo "  2. First-boot service runs setup.sh automatically"
echo "  3. Static IP is configured, services start"
echo "  4. Dashboard comes up on http://<pi-ip>:8080"
echo "  5. First-boot service disables itself"
echo ""
echo "The recipient just needs to:"
echo "  1. Put this SD card in the Pi"
echo "  2. Plug in Ethernet (or Wi-Fi is configured if you set it in Pi Imager)"
echo "  3. Power on"
echo "  4. Wait ~2 minutes for first boot"
echo "  5. Set PS5 DNS to the Pi's IP"
echo "  6. Open User's Guide on the PS5 and jailbreak"
echo ""
echo "Safe to eject the SD card now."
