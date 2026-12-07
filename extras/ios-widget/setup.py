#!/usr/bin/env python3
"""Install the optional widget bridge for the current macOS user."""
import argparse
import ipaddress
import json
import os
from pathlib import Path
import plistlib
import secrets
import shutil
import subprocess
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("mac", help="Mac's Tailscale IPv4 address")
parser.add_argument("phone", help="iPhone's Tailscale IPv4 address")
args = parser.parse_args()
network = ipaddress.ip_network("100.64.0.0/10")
try:
    if args.mac == args.phone or not all(ipaddress.ip_address(ip) in network for ip in (args.mac, args.phone)):
        raise ValueError
except ValueError:
    parser.error("Supply two different Tailscale IPv4 addresses.")
os.umask(0o077)
base = Path.home() / "Library/Application Support/Insomnia Widget"
base.mkdir(parents=True, exist_ok=True)
label = "app.insomnia.ios-widget"
source = Path(__file__).resolve().parent
for name in ("bridge.py", "eye-open.png", "eye-closed.png"):
    shutil.copyfile(source / name, base / name)
config = base / "config.json"
details = json.loads(config.read_text()) if config.exists() else {}
details.update(mac=args.mac, phone=args.phone)
details.setdefault("port", 47819)
details.setdefault("key", secrets.token_urlsafe(32))
config.write_text(json.dumps(details))
config.chmod(0o600)
agents = Path.home() / "Library/LaunchAgents"
agents.mkdir(parents=True, exist_ok=True)
target = f"gui/{os.getuid()}"
plist = agents / f"{label}.plist"
subprocess.run(["/bin/launchctl", "bootout", f"{target}/{label}"], capture_output=True)
plist.write_bytes(plistlib.dumps({
    "Label": label,
    "ProgramArguments": [sys.executable, str(base / "bridge.py")],
    "RunAtLoad": True,
    "KeepAlive": True,
    "ThrottleInterval": 20,
    "StandardErrorPath": str(base / "bridge-error.log"),
}))
subprocess.run(["/bin/launchctl", "bootstrap", target, str(plist)], check=True)
print(f'Endpoint: http://{args.mac}:{details["port"]}')
print(f'Private key: {details["key"]}')
