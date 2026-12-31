# PS5-Kraken-Pi

Plug-and-play PS5 jailbreak host for Raspberry Pi. Point the PS5's DNS at the Pi, open the User Guide in the browser, and hit Jailbreak — the Pi handles the exploit chain, loads HEN, and gives you a web dashboard to manage homebrew.

Built for Raspberry Pi 3 Model B v1.2 (also works on Pi 3B+, Pi 4, Pi 5).

## What it does

1. **Hosts the exploit** — HTTPS server + fake DNS directs the PS5 browser to the WebKit/Inkjet exploit
2. **Loads HEN** — Sends kstuff-ng-p2k and nexHEN payloads over TCP 9021
3. **Web dashboard** — Install emulators, stores, and tools from `http://pi-ip:8080`
4. **Firmware detection** — Automatically detects the PS5's firmware version and shows compatibility
5. **Game management** — USB auto-detect, remote upload (drag and drop), NAS sync, one-tap copy to PS5
6. **Auto-updates** — Pulls from GitHub every hour, restarts services only when needed
7. **WireGuard VPN** (optional) — Split-tunnel remote access that doesn't touch the host network

## Quick start

### 1. Flash the SD card

Use Raspberry Pi Imager to write **Raspberry Pi OS Lite (64-bit)** to a microSD card. In the imager settings:
- Enable SSH
- Set username/password
- Set Wi-Fi (or use Ethernet — recommended)

### 2. Boot and SSH in

```bash
ssh pi@<pi-ip>
```

### 3. Run setup

```bash
git clone https://github.com/sg-carlyon/PS5-Kraken-Pi.git
cd PS5-Kraken-Pi
sudo bash setup.sh
```

Setup installs dependencies, generates certs, creates systemd services, and starts everything. It will ask if you want to set up WireGuard VPN for remote maintenance.

### 4. Configure the PS5

On the PS5: **Settings → Network → Set Up Internet Connection**
- DNS Settings: **Manual**
- Primary DNS: `<Pi IP address>`
- Secondary DNS: `0.0.0.0`

### 5. Jailbreak

1. On the PS5, open **Settings → User's Guide**
2. The exploit page loads automatically
3. Tap **Jailbreak**, wait for success
4. Tap **Load HEN**
5. Done — open `http://<pi-ip>:8080` to manage apps

## WireGuard VPN (remote maintenance)

The optional WireGuard setup creates a **split tunnel** so you can maintain the Pi remotely without affecting the host network:

- Only your management traffic goes through the VPN
- The PS5, the host's internet, and all other devices are unaffected
- No DNS changes, no default route hijack

### Setup during install

Say **y** when setup asks about WireGuard. It generates keys, writes configs, and shows a QR code you can scan with the WireGuard phone app.

### Setup after install

```bash
sudo bash /opt/ps5-kraken/scripts/wireguard-setup.sh
```

### What you need on the host network

- **Port forward** UDP 51820 to the Pi's LAN IP on the router
- If the public IP changes, set up **Dynamic DNS** (DuckDNS, No-IP, etc.)

### Connecting from home

Once WireGuard is running on both ends:
```bash
# Dashboard
http://10.66.66.2:8080

# SSH
ssh ps5kraken@10.66.66.2

# Check tunnel
ping 10.66.66.2
```

## Firmware detection

When the PS5 visits the exploit page, the Pi captures its firmware version from the browser's User-Agent and displays it on the dashboard. It also shows whether the firmware is supported (up to 14.42).

This happens automatically — no button to press.

## Game management

### USB drive (plug into the Pi)

Plug a USB drive with game files into the Pi. A udev rule auto-mounts it and scans for recognized formats:

| Extension | Platform |
|-----------|----------|
| `.iso`, `.bin`, `.chd` | PS2 |
| `.pkg` | PS5/PS4 |
| `.wbfs` | Wii |
| `.nsp`, `.xci` | Switch |
| `.wux` | Wii U |

Open the **USB drive** section on the dashboard and tap **Copy to PS5** next to any game.

### Remote upload (via browser or WireGuard)

Open the dashboard from anywhere (locally or through the WireGuard tunnel), expand **Upload a game remotely**, pick a platform, then drag and drop a file or click to browse. The file uploads to the Pi, then auto-copies to the PS5.

### NAS sync

If you configure NAS credentials in `/opt/ps5-kraken/config/kraken.env`, the **Find new games on NAS** button compares NAS folders to the PS5 and offers to copy anything missing.

## Auto-updates

A systemd timer checks GitHub every hour. If new commits are found:
- Pulls the latest code
- Restarts only the services whose files changed
- Logs to `/var/log/ps5-kraken-update.log`

To set the remote after a local install:
```bash
cd /opt/ps5-kraken
sudo git remote add origin https://github.com/sg-carlyon/PS5-Kraken-Pi.git
```

## File layout

```
├── host.py                 # HTTPS exploit host + FakeDNS
├── dashboard.py            # Web dashboard (:8080)
├── setup.sh                # One-shot installer
├── deploy-all.py           # Batch app installer
├── jailbreak.sh            # Jailbreak helper script
├── probe_tracker.py/.html  # Exploit probe diagnostics
├── scripts/
│   ├── auto-update.sh      # Hourly git pull + smart restart
│   ├── wireguard-setup.sh  # Split-tunnel VPN setup
│   ├── usb-watcher.sh      # USB auto-mount (called by udev)
│   └── scan-usb-games.py   # Scans USB for game files
├── artifacts/              # Payloads and homebrew PKGs
├── uploads/                # Staging area for remote uploads (not in git)
├── document/               # Exploit HTML served to PS5
├── certs/                  # Self-signed TLS cert (regenerated on setup)
└── config/                 # Runtime config (not in git)
```

## Included homebrew

| App | Description |
|-----|-------------|
| PS5SX2 | PS2 emulator |
| PS5SX3 | PS3 emulator |
| Porpoise | PPSSPP PSP emulator |
| PlayTendoh / PlayDEN | Nintendo emulators |
| RecompStore | N64 recomp store |
| ProsperoStore | Homebrew app store |
| ActionSTORE PS3 | PS3 PSN store for PS5SX3 |
| Jobeeslair / BlackBox | PKG install services |
| Pegasus | Frontend launcher |
| PS5Save | Save manager |
| PSBox | Cloud gaming |
| PS5LM | Local AI chat |
| ProsperoDrop | Download/torrent manager |
| Prism5 | Multimedia player |
| Activator | App activator |

## Troubleshooting

**PS5 says "Can't connect to DNS"**
- Check the Pi is running: `systemctl status ps5-host`
- Verify the Pi's IP hasn't changed: `hostname -I`

**Jailbreak fails**
- Restart the host: `sudo systemctl restart ps5-host`
- Make sure the PS5 is on a supported firmware (up to 14.42)

**Dashboard not loading**
- Check: `sudo systemctl status ps5-dashboard`
- Restart: `sudo systemctl restart ps5-dashboard`

**WireGuard not connecting**
- Check: `sudo wg show`
- Make sure UDP 51820 is forwarded on the remote router
- Verify the endpoint IP/DDNS is correct in your home config

## License

See [LICENSE](LICENSE).
