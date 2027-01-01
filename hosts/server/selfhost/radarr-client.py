import json
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET
from urllib.error import URLError

key = ET.parse(sys.argv[1]).findtext("ApiKey")
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def api(path, data=None):
    request = urllib.request.Request(
        "http://127.0.0.1:7878/api/v3/" + path,
        data=json.dumps(data).encode() if data is not None else None,
        headers={"X-Api-Key": key, "Content-Type": "application/json"},
    )
    with opener.open(request, timeout=10) as response:
        return response.read()


for attempt in range(10):
    try:
        clients = json.loads(api("downloadclient"))
        for client in clients:
            if client["enable"] and client["implementation"].lower() == "qbittorrent":
                api("downloadclient/test", client)
                print("Radarr qBittorrent client test passed")
        api("command", {"name": "CheckHealth"})
        break
    except (URLError, TimeoutError):
        if attempt == 9:
            raise
        time.sleep(3)
