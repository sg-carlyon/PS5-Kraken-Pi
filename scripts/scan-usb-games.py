#!/usr/bin/env python3
"""Scan a mount point for game files and output JSON."""
import json
import os
import sys

GAME_EXTENSIONS = {
    ".iso": "ps2",
    ".bin": "ps2",
    ".cue": "ps2",
    ".chd": "ps2",
    ".pkg": "ps5",
    ".rpcs3": "ps3",
    ".wbfs": "wii",
    ".wux": "wiiu",
    ".nsp": "switch",
    ".xci": "switch",
}

PLATFORM_NAMES = {
    "ps2": "PS2",
    "ps3": "PS3",
    "ps5": "PS5/PS4",
    "wii": "Wii",
    "wiiu": "Wii U",
    "switch": "Switch",
}

def scan(root):
    games = []
    for dirpath, _, filenames in os.walk(root):
        for name in filenames:
            ext = os.path.splitext(name)[1].lower()
            platform = GAME_EXTENSIONS.get(ext)
            if not platform:
                continue
            full = os.path.join(dirpath, name)
            try:
                size = os.path.getsize(full)
            except OSError:
                continue
            if size < 1024 * 1024:
                continue
            games.append({
                "name": name,
                "path": full,
                "platform": platform,
                "platform_name": PLATFORM_NAMES.get(platform, platform),
                "size": size,
                "size_mb": round(size / 1048576, 1),
            })
    games.sort(key=lambda g: (g["platform"], g["name"].lower()))
    return games

if __name__ == "__main__":
    root = sys.argv[1] if len(sys.argv) > 1 else "/media/ps5kraken"
    result = {"games": scan(root)}
    json.dump(result, sys.stdout, indent=2)
    print()
