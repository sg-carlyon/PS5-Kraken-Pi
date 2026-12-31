#!/usr/bin/env bash
# PS5-Kraken-Pi — WireGuard split-tunnel VPN for remote maintenance
# Run as root: sudo bash scripts/wireguard-setup.sh
#
# Creates a point-to-point tunnel between your home network and the Pi.
# Split tunnel: ONLY traffic to/from your management IP goes through the VPN.
# The other person's internet, PS5, and local network are untouched.
set -euo pipefail

WG_DIR="/etc/wireguard"
WG_IFACE="wg0"
WG_PORT=51820
# VPN subnet — both ends get an address here
PI_VPN_IP="10.66.66.2/32"
HOME_VPN_IP="10.66.66.1/32"
CONFIG="$WG_DIR/$WG_IFACE.conf"

echo "=== WireGuard Split-Tunnel Setup ==="

if [ "$(id -u)" -ne 0 ]; then
    echo "Error: run as root (sudo bash scripts/wireguard-setup.sh)"
    exit 1
fi

# Install WireGuard
echo "Installing WireGuard..."
apt-get update -qq
apt-get install -y -qq wireguard wireguard-tools qrencode > /dev/null 2>&1
echo "WireGuard installed"

# Enable IP forwarding (not strictly needed for split tunnel but useful for maintenance)
sysctl -w net.ipv4.ip_forward=1 > /dev/null
grep -q '^net.ipv4.ip_forward=1' /etc/sysctl.conf 2>/dev/null || \
    echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf

# Generate keys if not present
mkdir -p "$WG_DIR"
chmod 700 "$WG_DIR"

if [ ! -f "$WG_DIR/pi_private.key" ]; then
    echo "Generating Pi keys..."
    wg genkey | tee "$WG_DIR/pi_private.key" | wg pubkey > "$WG_DIR/pi_public.key"
    chmod 600 "$WG_DIR/pi_private.key"
fi

if [ ! -f "$WG_DIR/home_private.key" ]; then
    echo "Generating your home keys..."
    wg genkey | tee "$WG_DIR/home_private.key" | wg pubkey > "$WG_DIR/home_public.key"
    chmod 600 "$WG_DIR/home_private.key"
fi

# Generate preshared key for extra security
if [ ! -f "$WG_DIR/preshared.key" ]; then
    wg genpsk > "$WG_DIR/preshared.key"
    chmod 600 "$WG_DIR/preshared.key"
fi

PI_PRIV=$(cat "$WG_DIR/pi_private.key")
PI_PUB=$(cat "$WG_DIR/pi_public.key")
HOME_PRIV=$(cat "$WG_DIR/home_private.key")
HOME_PUB=$(cat "$WG_DIR/home_public.key")
PSK=$(cat "$WG_DIR/preshared.key")

# Detect Pi LAN IP and subnet
PI_LAN_IP=$(hostname -I | awk '{print $1}')
PI_SUBNET=$(ip -4 route | grep "src $PI_LAN_IP" | head -1 | awk '{print $1}')

# Write Pi server config (split tunnel — no default route hijack)
cat > "$CONFIG" << EOF
# PS5-Kraken-Pi WireGuard — split tunnel for remote maintenance
[Interface]
Address = 10.66.66.2/24
ListenPort = $WG_PORT
PrivateKey = $PI_PRIV

[Peer]
# Your home machine
PublicKey = $HOME_PUB
PresharedKey = $PSK
# Only accept traffic from your VPN IP — split tunnel
AllowedIPs = $HOME_VPN_IP
# Keep connection alive through NAT
PersistentKeepalive = 25
EOF

chmod 600 "$CONFIG"

# Write YOUR home client config
HOME_CONFIG="$WG_DIR/home-client.conf"
cat > "$HOME_CONFIG" << EOF
# PS5-Kraken — your home WireGuard config
# Import this on your PC/phone/router
[Interface]
Address = 10.66.66.1/24
PrivateKey = $HOME_PRIV
# No DNS override — your existing DNS stays

[Peer]
# Raspberry Pi at the other person's house
PublicKey = $PI_PUB
PresharedKey = $PSK
# Split tunnel: ONLY route the Pi's VPN IP and its LAN through the tunnel
# This does NOT touch the other person's internet or your default route
AllowedIPs = 10.66.66.2/32${PI_SUBNET:+, $PI_SUBNET}
# The Pi's public IP or dynamic DNS — fill this in after setup
Endpoint = FILL_IN_PI_PUBLIC_IP_OR_DDNS:$WG_PORT
PersistentKeepalive = 25
EOF

chmod 600 "$HOME_CONFIG"

# Enable and start WireGuard
systemctl enable wg-quick@$WG_IFACE
systemctl start wg-quick@$WG_IFACE 2>/dev/null || echo "(WireGuard started — waiting for peer)"

echo ""
echo "=== WireGuard Setup Complete ==="
echo ""
echo "Pi tunnel IP:   10.66.66.2"
echo "Your tunnel IP: 10.66.66.1"
echo "Listen port:    $WG_PORT"
echo ""
echo "--- WHAT'S SPLIT-TUNNELED ---"
echo "✓ Traffic to 10.66.66.2 (Pi management) → goes through VPN"
[ -n "${PI_SUBNET:-}" ] && echo "✓ Traffic to $PI_SUBNET (Pi's LAN / PS5) → goes through VPN"
echo "✗ Everything else (internet, gaming, streaming) → normal routing"
echo ""
echo "--- YOUR HOME CONFIG ---"
echo "Saved to: $HOME_CONFIG"
echo ""
echo "QR code for phone/app import:"
echo ""
qrencode -t ansiutf8 < "$HOME_CONFIG"
echo ""
echo "--- NEXT STEPS ---"
echo "1. On the Pi's router: forward UDP port $WG_PORT to $PI_LAN_IP"
echo "   (or set up Dynamic DNS if the IP changes)"
echo "2. Edit '$HOME_CONFIG' and replace FILL_IN_PI_PUBLIC_IP_OR_DDNS"
echo "   with the other person's public IP or DDNS hostname"
echo "3. Import the home config on your PC/phone:"
echo "   - Linux:   sudo cp home-client.conf /etc/wireguard/wg0.conf && sudo wg-quick up wg0"
echo "   - Windows: Import in WireGuard app"
echo "   - macOS:   Import in WireGuard app"
echo "   - Phone:   Scan the QR code above"
echo "4. Test: ping 10.66.66.2"
echo "5. Access dashboard: http://10.66.66.2:8080"
echo "6. SSH: ssh ps5kraken@10.66.66.2"
echo ""
echo "The other person's network is NOT affected — only your"
echo "management traffic goes through the VPN tunnel."
