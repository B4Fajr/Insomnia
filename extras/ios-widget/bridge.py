import datetime as dt
import hmac
import ipaddress
import plistlib
import http.server
import json
import os
import pathlib
import socket
import subprocess
import sys
import threading

home = pathlib.Path(__file__).parent
config_path = pathlib.Path(os.environ.get("INSOMNIA_WIDGET_CONFIG", pathlib.Path.home() / "Library/Application Support/Insomnia Widget/config.json"))
cfg = json.loads(config_path.read_text())

action_lock = threading.Lock()
journal = pathlib.Path.home() / "Library/Application Support/Insomnia/session.json"
app = str(pathlib.Path.home() / "Applications/Insomnia.app/Contents/MacOS/Insomnia")
def timer_status():
    running = subprocess.run(["/usr/bin/pgrep", "-fx", app], capture_output=True, timeout=2).returncode == 0
    if not running:
        return {"active": False}
    try:
        doc = json.loads(journal.read_text())
    except FileNotFoundError:
        return {"active": False}
    raw = doc["endsAt"]
    end = dt.datetime.fromisoformat(raw.replace("Z", "+00:00"))
    return {"active": end > dt.datetime.now(dt.timezone.utc), "endsAt": raw}
class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True
    def get_request(self):
        conn, addr = super().get_request()
        conn.settimeout(4)
        return conn, addr
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def reply(self, code, data):
        body = json.dumps(data, separators=(",", ":")).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def do_POST(self):
        if (self.client_address[0] != cfg["phone"] or
            self.path != "/action" or not self.has_key() or
            self.headers.get("X-Insomnia-Widget") != "1" or
            self.headers.get("Content-Type") != "application/json"):
            self.reply(404, {"error":"not found"}); return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 1 <= length <= 80: raise ValueError
            action = json.loads(self.rfile.read(length))["action"]
            if action not in ("add", "subtract"): raise ValueError
        except (ValueError, TypeError, KeyError, OSError):
            self.reply(400, {"error":"invalid action"}); return
        if not action_lock.acquire(blocking=False):
            self.reply(409, {"error":"busy"}); return
        try:
            with pathlib.Path(app).parent.parent.joinpath("Info.plist").open("rb") as plist:
                if plistlib.load(plist).get("InsomniaSessionCommandVersion", 0) < 2:
                    self.reply(503, {"ok":False,"error":"install the widget-capable fork build"}); return
            verb = {"add": "extend", "subtract": "shorten"}[action]
            result = subprocess.run([app, "--session", verb, "3600"], capture_output=True, timeout=20)
            data = timer_status()
            if result.returncode == 0:
                data["ok"] = True
                self.reply(200, data)
            else:
                data["ok"] = False
                data["error"] = "action not confirmed"
                self.reply(409, data)
        except (OSError, subprocess.SubprocessError, ValueError, TypeError, KeyError):
            self.reply(503, {"ok":False,"error":"action not confirmed"})
        finally:
            action_lock.release()
    def has_key(self):
        value = self.headers.get("Authorization", "").encode()
        expected = ("Bearer " + cfg["key"]).encode()
        return hmac.compare_digest(value, expected)
    def do_GET(self):
        if self.client_address[0] in (cfg["mac"], cfg["phone"]) and self.has_key():
            for icon in ("eye-open.png", "eye-closed.png"):
                if self.path == "/" + icon:
                    body = (home / icon).read_bytes()
                    self.send_response(200)
                    self.send_header("Content-Type", "image/png")
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                    return
        if self.client_address[0] not in (cfg["mac"], cfg["phone"]) or self.path != "/status" or not self.has_key():
            self.reply(404, {"error":"not found"}); return
        try:
            data = timer_status()
        except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
            self.reply(503, {"error":"status unavailable"}); return
        if self.client_address[0] == cfg["phone"]:
            print(dt.datetime.now(dt.timezone.utc).isoformat(), "iPhone read status", flush=True)
        self.reply(200, data)
if __name__ == "__main__":
    private_range = ipaddress.ip_network("100.64.0.0/10")
    if any(ipaddress.ip_address(cfg[device]) not in private_range for device in ("mac", "phone")):
        sys.exit("Use the two Tailscale IPv4 addresses, not LAN or public addresses.")
    if not isinstance(cfg["key"], str) or len(cfg["key"]) < 32:
        sys.exit("Set a random key at least 32 characters long.")
    with Server((cfg["mac"], cfg["port"]), Handler) as service:
        service.serve_forever()
