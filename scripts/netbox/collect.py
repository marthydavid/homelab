#!/usr/bin/env python3
"""Collect router and cluster facts for sync.py without ssh, jq or kubectl (stdlib only).

Used by the netbox-sync CronJob on nas; collect.sh stays the laptop variant (SSH + kube contexts).

  - RouterOS (CRS354, GDL-Main): DHCP leases, ARP and static DNS over the API (api-ssl, port 8729),
    as user ROS_USER / ROS_PASSWORD (read-only group netbox-ro, address-limited on the routers).
    Writes <dir>/crs.json and <dir>/gdl.json. An unreachable router is skipped (no file).
  - Kubernetes (in-cluster service account): LoadBalancer services -> <dir>/sm4-lbsvc.json

Usage: ROS_USER=... ROS_PASSWORD=... scripts/netbox/collect.py <dir>
"""
import json
import os
import socket
import ssl
import sys
import urllib.request

ROUTERS = {"crs": "192.168.10.1", "gdl": "192.168.0.1"}


class RouterOS:
    """Minimal RouterOS API client (https://help.mikrotik.com/docs/display/ROS/API)."""

    def __init__(self, host, user, password, port=8729, timeout=15):
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE  # self-signed router certificate; the network path is the LAN
        self.s = ctx.wrap_socket(socket.create_connection((host, port), timeout=timeout))
        self.talk(["/login", f"=name={user}", f"=password={password}"])

    @staticmethod
    def _len(n):
        if n < 0x80:
            return bytes([n])
        if n < 0x4000:
            return (n | 0x8000).to_bytes(2, "big")
        if n < 0x200000:
            return (n | 0xC00000).to_bytes(3, "big")
        if n < 0x10000000:
            return (n | 0xE0000000).to_bytes(4, "big")
        return b"\xf0" + n.to_bytes(4, "big")

    def _read(self, n):
        buf = b""
        while len(buf) < n:
            chunk = self.s.recv(n - len(buf))
            if not chunk:
                raise ConnectionError("connection closed")
            buf += chunk
        return buf

    def _word(self):
        b = self._read(1)[0]
        if b < 0x80:
            n = b
        elif b < 0xC0:
            n = ((b & 0x3F) << 8) | self._read(1)[0]
        elif b < 0xE0:
            n = ((b & 0x1F) << 16) | int.from_bytes(self._read(2), "big")
        elif b < 0xF0:
            n = ((b & 0x0F) << 24) | int.from_bytes(self._read(3), "big")
        else:
            n = int.from_bytes(self._read(4), "big")
        return self._read(n).decode("utf-8", "replace")

    def talk(self, words):
        self.s.sendall(b"".join(self._len(len(w.encode())) + w.encode() for w in words) + b"\x00")
        rows = []
        while True:
            sentence = []
            while (w := self._word()) != "":
                sentence.append(w)
            kind, attrs = sentence[0], {}
            for w in sentence[1:]:
                if w.startswith("="):
                    k, _, v = w[1:].partition("=")
                    attrs[k] = v
            if kind == "!re":
                rows.append(attrs)
            elif kind == "!trap" or kind == "!fatal":
                raise RuntimeError(f"{words[0]}: {attrs.get('message', sentence)}")
            elif kind == "!done":
                return rows

    def print(self, path):
        return self.talk([path + "/print"])


def flags(r):
    """Translate API booleans to the flag letters of `print terse` that sync.py understands."""
    f = ""
    for key, letter in (("disabled", "X"), ("dynamic", "D"), ("complete", "C")):
        if r.pop(key, "false") == "true":
            f += letter
    r["_flags"] = f
    return r


def collect_router(host, user, password):
    api = RouterOS(host, user, password)
    rows = []
    for r in api.print("/ip/dhcp-server/lease"):
        rows.append(flags(r))
    for r in api.print("/ip/arp"):
        if r.get("invalid") != "true":
            rows.append(flags(r))
    for r in api.print("/ip/dns/static"):
        r.setdefault("type", "A")
        rows.append(flags(r))
    return rows


def k8s_lb_services():
    sa = "/var/run/secrets/kubernetes.io/serviceaccount"
    host, port = os.environ.get("KUBERNETES_SERVICE_HOST"), os.environ.get("KUBERNETES_SERVICE_PORT", "443")
    if not host or not os.path.exists(f"{sa}/token"):
        return None
    ctx = ssl.create_default_context(cafile=f"{sa}/ca.crt")
    req = urllib.request.Request(f"https://{host}:{port}/api/v1/services",
                                 headers={"Authorization": "Bearer " + open(f"{sa}/token").read().strip()})
    items = json.load(urllib.request.urlopen(req, context=ctx, timeout=30))["items"]
    return [{"ns": s["metadata"]["namespace"], "name": s["metadata"]["name"],
             "ips": [i["ip"] for i in s.get("status", {}).get("loadBalancer", {}).get("ingress", []) if i.get("ip")]}
            for s in items if s["spec"].get("type") == "LoadBalancer"]


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    user, password = os.environ["ROS_USER"], os.environ["ROS_PASSWORD"]
    failed = []
    for name, host in ROUTERS.items():
        try:
            rows = collect_router(host, user, password)
        except Exception as e:  # noqa: BLE001 - an unreachable router must not fail the run
            print(f"WARN: {name} ({host}) skipped: {e}", file=sys.stderr)
            failed.append(name)
            continue
        json.dump(rows, open(os.path.join(d, f"{name}.json"), "w"), indent=1)
        print(f"{name}: {len(rows)} rows")
    try:
        svcs = k8s_lb_services()
    except Exception as e:  # noqa: BLE001 - sync.py then leaves LoadBalancer IPs alone
        print(f"WARN: Kubernetes services skipped: {e}", file=sys.stderr)
        svcs = None
    if svcs is not None:
        json.dump(svcs, open(os.path.join(d, "sm4-lbsvc.json"), "w"), indent=1)
        print(f"sm4: {len(svcs)} LoadBalancer services")
    if len(failed) == len(ROUTERS):
        raise SystemExit("no router reachable")


if __name__ == "__main__":
    main()
