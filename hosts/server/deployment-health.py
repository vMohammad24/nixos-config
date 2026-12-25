import hashlib
import json
import re
import subprocess as sp
import sys
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

CONFIG = Path("/etc/server-deploy.json")
APPS = {"sonarr": (8989, "v3/health"), "radarr": (7878, "v3/health"),
        "prowlarr": (9696, "v1/health"), "bazarr": (6767, "system/health")}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def get(url, key=None):
    req = urllib.request.Request(url, headers={"X-Api-Key": key} if key else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect()).open(req, timeout=6) as response:
        if response.status != 200:
            raise ValueError("unexpected HTTP status")
        return response.read()


def check_app(app, root):
    port, path = APPS[app]
    if app == "bazarr":
        key = (root / "secrets/bazarr.api-key").read_text().strip()
    else:
        key = ET.parse(root / app / "config.xml").findtext("ApiKey")
    if not key:
        raise ValueError("missing API key")
    issues = json.loads(get(f"http://127.0.0.1:{port}/api/{path}", key))
    if app == "bazarr":
        issues = issues["data"]
    if not isinstance(issues, list) or any(i.get("type", "error").lower() == "error" for i in issues):
        raise ValueError("unhealthy API")


def probe(config):
    units = list(config["services"]) + list(config["tunnels"]) + [
        "sshd", "nginx", "nscd", "unbound", "prometheus", "wg", "qbittorrent", "postgresql"]
    for unit in units:
        if sp.run(["systemctl", "is-active", "--quiet", unit + ".service"]).returncode:
            sys.exit(f"{unit} is unavailable")
    for unit, port in config["tunnels"].items():
        try:
            url = f"http://127.0.0.1:{port}"
            if json.loads(get(url + "/ready"))["readyConnections"] < 1:
                raise ValueError
            if not re.search(rb"^cloudflared_tunnel_ha_connections [1-9]", get(url + "/metrics"), re.M):
                raise ValueError
        except Exception:
            sys.exit(f"{unit} has no ready tunnel connection")
    for app in APPS:
        if sp.run(["runuser", "-u", app, "--", sys.executable, "-I", __file__, app]).returncode:
            sys.exit(1)
    for url in ("https://vmohammad.dev/", "https://status.atums.world/"):
        status = sp.check_output(["curl", "-q", "-fsS", "--max-time", "8", "-o", "/dev/null",
                                  "-w", "%{http_code}", url])
        if status != b"200":
            sys.exit(f"Unexpected HTTP status at {url}")
    if sp.check_output(["systemctl", "--failed", "--no-legend", "--plain"]).strip():
        sys.exit("Failed systemd units")
    sp.run(["/run/current-system/sw/bin/server-report", "--check-health"], check=True)
    states = sp.check_output(["systemctl", "show", "-p", "Id,InvocationID,NRestarts",
                              *[u + ".service" for u in units]])
    print(hashlib.sha256(states).hexdigest())


if __name__ == "__main__":
    config = json.loads(CONFIG.read_text())
    if len(sys.argv) == 1:
        probe(config)
    else:
        try:
            check_app(sys.argv[1], Path(config["nixarr"]))
        except Exception as error:
            sys.exit(f"{sys.argv[1]} API check failed ({type(error).__name__})")
