#!/bin/bash
# ==============================================================================
# hello.sh — "Hello from Azure" on port 80
#
# The subnet has no way out, so nothing is installed: python3 is already on the
# Ubuntu image. The page names the instance and, on its last line, the
# source address the request arrived from.
# ==============================================================================

set -euo pipefail

mkdir -p /opt/hello

cat > /opt/hello/hello.py <<'PY'
import json
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

IMDS = "http://169.254.169.254/metadata/instance?api-version=2021-02-01"


def imds():
    # Azure's metadata service answers only with this header, and only
    # from the VM itself.
    req = urllib.request.Request(IMDS, headers={"Metadata": "true"})
    return json.loads(urllib.request.urlopen(req, timeout=5).read())


META = imds()
VM = META["compute"]["name"]
REGION = META["compute"]["location"]
IP = META["network"]["interface"][0]["ipv4"]["ipAddress"][0]["privateIpAddress"]


class Hello(BaseHTTPRequestHandler):
    def do_GET(self):
        body = (
            "Hello from Azure\n"
            f"VM:          {VM}\n"
            f"Private IP:  {IP}\n"
            f"Region:      {REGION}\n"
            f"You came from: {self.client_address[0]}\n"
        ).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


ThreadingHTTPServer(("0.0.0.0", 80), Hello).serve_forever()
PY

cat > /etc/systemd/system/hello.service <<'UNIT'
[Unit]
Description=Hello from Azure on port 80
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/bin/python3 /opt/hello/hello.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now hello.service
