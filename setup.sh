#!/usr/bin/env bash
# PS5-Kraken-Pi — one-shot setup for Raspberry Pi
# Run as root: sudo bash setup.sh
set -euo pipefail

INSTALL_DIR="/opt/ps5-kraken"
REPO_URL=""  # filled in by first-boot or user
SERVICE_USER="ps5kraken"
BRANCH="main"

echo "=== PS5-Kraken-Pi Setup ==="

# Must be root
if [ "$(id -u)" -ne 0 ]; then
    echo "Error: run as root (sudo bash setup.sh)"
    exit 1
fi

# Detect Pi model
PI_MODEL=$(cat /proc/device-tree/model 2>/dev/null || echo "Unknown")
echo "Hardware: $PI_MODEL"

# Install dependencies
echo "Installing packages..."
apt-get update -qq
apt-get install -y -qq python3 python3-pip git smbclient exfat-fuse exfat-utils ntfs-3g > /dev/null 2>&1
echo "Packages installed"

# Create service user if missing
if ! id "$SERVICE_USER" &>/dev/null; then
    useradd -r -s /usr/sbin/nologin -d "$INSTALL_DIR" "$SERVICE_USER"
    echo "Created user $SERVICE_USER"
fi

# Set up install directory
if [ -d "$INSTALL_DIR/.git" ]; then
    echo "Existing install at $INSTALL_DIR, pulling updates..."
    cd "$INSTALL_DIR"
    git pull --ff-only origin "$BRANCH" || true
else
    if [ -n "$REPO_URL" ]; then
        echo "Cloning from $REPO_URL..."
        git clone -b "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
    else
        echo "Copying local files..."
        SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
        mkdir -p "$INSTALL_DIR"
        rsync -a --exclude='.git' "$SCRIPT_DIR/" "$INSTALL_DIR/"
        cd "$INSTALL_DIR"
        git init
        git add -A
        git commit -m "Initial Pi setup" --allow-empty
    fi
fi

chown -R "$SERVICE_USER":"$SERVICE_USER" "$INSTALL_DIR"

# Generate self-signed cert if missing
if [ ! -f "$INSTALL_DIR/certs/localhost.pem" ]; then
    echo "Generating self-signed certificate..."
    mkdir -p "$INSTALL_DIR/certs"
    openssl req -x509 -newkey rsa:2048 -keyout "$INSTALL_DIR/certs/localhost.key" \
        -out "$INSTALL_DIR/certs/localhost.pem" -days 3650 -nodes \
        -subj "/CN=PS5-Kraken-Pi" 2>/dev/null
    cat "$INSTALL_DIR/certs/localhost.key" >> "$INSTALL_DIR/certs/localhost.pem"
    rm "$INSTALL_DIR/certs/localhost.key"
    echo "Certificate generated"
fi

# Detect Pi IP
PI_IP=$(hostname -I | awk '{print $1}')
GATEWAY=$(ip route | awk '/default/ {print $3; exit}')
IFACE=$(ip route | awk '/default/ {print $5; exit}')
echo "Pi IP: $PI_IP (interface: $IFACE, gateway: $GATEWAY)"

# --- Static IP ---
echo ""
echo "A static IP means the dashboard address never changes."
echo "Current IP: $PI_IP on $IFACE (gateway $GATEWAY)"
read -rp "Set a static IP? [Y/n] " SETUP_STATIC
if [[ "${SETUP_STATIC,,}" != "n" ]]; then
    read -rp "Static IP to use [$PI_IP]: " STATIC_IP
    STATIC_IP="${STATIC_IP:-$PI_IP}"
    read -rp "Gateway [$GATEWAY]: " STATIC_GW
    STATIC_GW="${STATIC_GW:-$GATEWAY}"

    # Use dhcpcd if available (Raspberry Pi OS default), otherwise nmcli
    if command -v dhcpcd &>/dev/null && [ -f /etc/dhcpcd.conf ]; then
        # Remove any existing static config for this interface
        sed -i "/^# PS5-Kraken static/,/^$/d" /etc/dhcpcd.conf
        cat >> /etc/dhcpcd.conf << DHCPEOF

# PS5-Kraken static IP
interface $IFACE
static ip_address=$STATIC_IP/24
static routers=$STATIC_GW
static domain_name_servers=$STATIC_GW 8.8.8.8

DHCPEOF
        echo "Static IP configured via dhcpcd: $STATIC_IP"
    elif command -v nmcli &>/dev/null; then
        CONN=$(nmcli -t -f NAME,DEVICE con show --active | grep "$IFACE" | head -1 | cut -d: -f1)
        if [ -n "$CONN" ]; then
            nmcli con mod "$CONN" ipv4.addresses "$STATIC_IP/24" ipv4.gateway "$STATIC_GW" \
                ipv4.dns "$STATIC_GW 8.8.8.8" ipv4.method manual 2>/dev/null
            echo "Static IP configured via NetworkManager: $STATIC_IP"
        else
            echo "Warning: could not find active connection for $IFACE, skipping static IP"
        fi
    else
        echo "Warning: neither dhcpcd nor NetworkManager found, skipping static IP"
        echo "Set a static IP manually or use a DHCP reservation on the router"
    fi
    PI_IP="$STATIC_IP"
fi

# Write config
mkdir -p "$INSTALL_DIR/config"
cat > "$INSTALL_DIR/config/kraken.env" << ENVEOF
# PS5-Kraken-Pi configuration
# Edit PS5_IP once you know the console's address
PI_IP=$PI_IP
PS5_IP=auto
LISTEN_PORT=8080
ENVEOF

echo "Config written to $INSTALL_DIR/config/kraken.env"

# --- systemd services ---

cat > /etc/systemd/system/ps5-host.service << 'SVCEOF'
[Unit]
Description=PS5 Kraken Host (exploit + HEN loader)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/ps5-kraken
EnvironmentFile=-/opt/ps5-kraken/config/kraken.env
ExecStart=/usr/bin/python3 /opt/ps5-kraken/host.py --ip ${PI_IP} --auto-jailbreak --auto-hen-on-success
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
SVCEOF

cat > /etc/systemd/system/ps5-dashboard.service << 'SVCEOF'
[Unit]
Description=PS5 Kraken Dashboard
After=network-online.target ps5-host.service
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/ps5-kraken
EnvironmentFile=-/opt/ps5-kraken/config/kraken.env
ExecStart=/usr/bin/python3 /opt/ps5-kraken/dashboard.py
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
SVCEOF

# --- auto-update timer ---

cat > /etc/systemd/system/ps5-update.service << 'SVCEOF'
[Unit]
Description=PS5 Kraken Auto-Update
After=network-online.target

[Service]
Type=oneshot
WorkingDirectory=/opt/ps5-kraken
ExecStart=/opt/ps5-kraken/scripts/auto-update.sh
SVCEOF

cat > /etc/systemd/system/ps5-update.timer << 'SVCEOF'
[Unit]
Description=Check for PS5 Kraken updates hourly

[Timer]
OnBootSec=5min
OnUnitActiveSec=1h
RandomizedDelaySec=5min

[Install]
WantedBy=timers.target
SVCEOF

# --- USB auto-detect ---

mkdir -p /media/ps5kraken

cat > /etc/udev/rules.d/99-ps5kraken-usb.rules << 'UDEVEOF'
ACTION=="add", SUBSYSTEM=="block", ENV{ID_FS_USAGE}=="filesystem", RUN+="/opt/ps5-kraken/scripts/usb-watcher.sh add /dev/%k"
ACTION=="remove", SUBSYSTEM=="block", RUN+="/opt/ps5-kraken/scripts/usb-watcher.sh remove /dev/%k"
UDEVEOF

udevadm control --reload-rules 2>/dev/null || true
echo "USB auto-detect configured"

# --- Uploads directory for remote game push ---

mkdir -p "$INSTALL_DIR/uploads"
chown "$SERVICE_USER":"$SERVICE_USER" "$INSTALL_DIR/uploads"

# Enable and start
systemctl daemon-reload
systemctl enable ps5-host ps5-dashboard ps5-update.timer
systemctl start ps5-host ps5-dashboard ps5-update.timer

# --- Optional WireGuard VPN ---

read -rp "Set up WireGuard VPN for remote maintenance? [y/N] " SETUP_WG
if [[ "${SETUP_WG,,}" == "y" ]]; then
    bash "$INSTALL_DIR/scripts/wireguard-setup.sh"
fi

echo ""
echo "=== Setup complete ==="
echo "Pi IP:       $PI_IP"
echo "Dashboard:   http://$PI_IP:8080"
echo "Host:        https://$PI_IP (HTTPS :443 + DNS :53)"
echo ""
echo "Next steps:"
echo "  1. On the PS5: Settings → Network → DNS → Manual"
echo "     Primary DNS: $PI_IP"
echo "     Secondary DNS: 0.0.0.0"
echo "  2. Open User's Guide on the PS5"
echo "  3. Press Jailbreak, then Load HEN"
echo "  4. Open http://$PI_IP:8080 to manage apps"
echo ""
echo "To set the PS5 IP manually: edit /opt/ps5-kraken/config/kraken.env"
echo "Auto-updates check GitHub every hour."
if [[ "${SETUP_WG,,}" == "y" ]]; then
    echo "WireGuard VPN:   wg0 on UDP :51820 (split tunnel)"
fi
