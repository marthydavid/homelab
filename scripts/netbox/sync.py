#!/usr/bin/env python3
"""Sync the homelab network inventory into NetBox (idempotent, stdlib only).

Sources:
  - static knowledge below (sites, VLANs, prefixes, VIPs, pools) - edit here
  - RouterOS dumps (CRS354, GDL-Main): addresses, DHCP leases, ARP, static DNS
  - Kubernetes (metal1, nas/sm4): nodes, BareMetalHosts, MetalLB pools, LoadBalancer IPs, UDNs

Usage:
  scripts/netbox/collect.sh <dir>               # laptop: dump routers (SSH) + clusters into <dir>
  scripts/netbox/collect.py <dir>               # CronJob: routers over api-ssl + in-cluster services
  NETBOX_URL=https://netbox.marthy.xyz NETBOX_TOKEN=... scripts/netbox/sync.py <dir> [--dry-run]

Objects created by this script carry the tag "synced"; existing objects are updated in place,
never deleted. Discovered IPs (leases/ARP) keep any description you set by hand in NetBox, get a
"last_seen" date, and become "deprecated" after STALE_DAYS unseen (back to active when seen again).
"""
import datetime
import ipaddress
import json
import os
import re
import ssl
import sys
import urllib.error
import urllib.request

# --------------------------------------------------------------------------- static inventory

SITES = [
    {"slug": "gdl", "name": "GDL", "description": "Main site: homelab rack, CRS354, hAP ax3"},
    {"slug": "pcs", "name": "PCS", "description": "Family site (hAP ac2)"},
]

VRFS = [
    {"name": "metal1-cluster", "description": "metal1 OKD pod + service networks (cluster-internal)"},
    {"name": "metal1-udn", "description": "metal1 OVN-K user-defined networks (overlays)"},
    {"name": "nas-cluster", "description": "nas k3s pod + service networks (cluster-internal)"},
    {"name": "zerotier", "description": "ZeroTier overlay"},
]

ROLES = [
    ("lan", "LAN / clients"), ("mgmt", "Management / ILO"), ("servers", "Servers / node network"),
    ("provisioning", "Bare-metal provisioning"), ("loadbalancer", "LoadBalancer / VIP pool"),
    ("overlay", "Overlay / tunnel"), ("k8s-pods", "Kubernetes pod network"),
    ("k8s-services", "Kubernetes service network"), ("transit", "Point-to-point / transit"),
    ("wan", "WAN / public"),
]

VLANS = [  # vid, name, site, role, description
    (1, "default", "gdl", "lan", "Everyday use, untagged on GDL-Main bridge and CRS ether48"),
    (10, "lab-mgmt", "gdl", "mgmt", "HomeLab ILO / management, CRS vlan10"),
    (11, "lab-servers", "gdl", "servers", "HomeLab servers, metal1 node network (br-ex), CRS vlan11"),
    (100, "metal1-prov", "gdl", "provisioning", "metal1 managed provisioning network (metal3)"),
    (3000, "udn-evpn", "gdl", "overlay", "udn-evpn-demo VTEP/L2 VLAN on CRS"),
]

# prefix, site, vlan vid, vrf, role, status, description, is_pool, mark_utilized
PREFIXES = [
    ("192.168.0.0/24", "gdl", 1, None, "lan", "active", "GDL everyday LAN (GDL-Main bridge, DHCP)", False, False),
    ("192.168.10.0/24", "gdl", 10, None, "mgmt", "active", "HomeLab ILO / management (CRS vlan10, DHCP)", False, False),
    ("192.168.11.0/24", "gdl", 11, None, "servers", "active", "HomeLab servers / metal1 machine network (CRS vlan11)", False, False),
    ("172.22.0.0/24", "gdl", 100, None, "provisioning", "active", "metal1 provisioning network (Managed, metal3 DHCP)", False, False),
    ("192.168.20.0/24", "gdl", None, None, "loadbalancer", "active", "nas MetalLB pecs-pool (BGP via CRS bgp1, AS65530)", True, False),
    ("192.168.22.0/24", "gdl", None, None, "loadbalancer", "active", "metal1 MetalLB gateways range (blackholed on CRS)", False, False),
    ("192.168.22.0/25", "gdl", None, None, "loadbalancer", "active", "metal1 MetalLB pool 'gateways'", True, False),
    ("192.168.90.0/24", "gdl", None, None, "mgmt", "active", "CRS354 ether49 mgmt port network", False, False),
    ("192.168.216.0/24", "gdl", None, None, "overlay", "active", "MikroTik back-to-home VPN (GDL-Main)", False, False),
    ("192.168.1.0/24", "pcs", None, None, "lan", "active", "PCS everyday LAN", False, False),
    ("192.168.192.0/24", None, None, "zerotier", "overlay", "active", "ZeroTier network", False, False),
    ("10.99.0.0/24", "gdl", None, None, "overlay", "active", "udn-evpn-demo node loopbacks (static /32 routes on CRS)", False, False),
    ("192.168.254.0/24", "gdl", None, None, "transit", "reserved", "planned metal1 100G ring /31 links", False, False),
    # metal1 cluster-internal
    ("10.128.0.0/14", None, None, "metal1-cluster", "k8s-pods", "active", "metal1 clusterNetwork (hostPrefix /23)", True, False),
    ("172.30.0.0/16", None, None, "metal1-cluster", "k8s-services", "active", "metal1 serviceNetwork", True, False),
    ("100.64.0.0/16", None, None, "metal1-cluster", "transit", "active", "OVN-K internal join subnet (default)", False, False),
    ("100.88.0.0/16", None, None, "metal1-cluster", "transit", "active", "OVN-K internal transit-switch subnet (default)", False, False),
    ("169.254.0.0/17", None, None, "metal1-cluster", "transit", "active", "OVN-K masquerade subnet (default, OCP 4.17+)", False, False),
    # nas cluster-internal (k3s defaults)
    ("10.42.0.0/16", None, None, "nas-cluster", "k8s-pods", "active", "nas k3s cluster-cidr (flannel vxlan)", True, False),
    ("10.43.0.0/16", None, None, "nas-cluster", "k8s-services", "active", "nas k3s service-cidr", True, False),
]

# start, end, vrf, role, status, description
RANGES = [
    ("192.168.0.10/24", "192.168.0.254/24", None, "lan", "active", "GDL-Main DHCP pool 'dhcp'"),
    ("192.168.10.2/24", "192.168.10.254/24", None, "mgmt", "active", "CRS DHCP pool vlan10"),
    ("192.168.11.2/24", "192.168.11.254/24", None, "servers", "active", "CRS DHCP pool vlan11"),
    ("172.22.0.10/24", "172.22.0.254/24", None, "provisioning", "active", "metal3 provisioning DHCP range"),
    ("10.200.0.240/28", "10.200.0.255/28", "metal1-udn", "overlay", "reserved", "demoevpn reservedSubnets"),
]

# address, vrf, status, role, dns_name, description
IPS = [
    ("192.168.0.1/24", None, "active", None, "router.lan", "GDL-Main (hAP ax3) bridge, gateway"),
    ("192.168.0.254/24", None, "active", None, "", "CRS354 bridge address (DHCP from GDL-Main), iBGP to GDL-Main"),
    ("192.168.10.1/24", None, "active", None, "", "CRS354 vlan10 gateway"),
    ("192.168.10.32/24", None, "active", None, "", "CRS354 vlan10 DHCP client address"),
    ("192.168.11.1/24", None, "active", None, "", "CRS354 vlan11 gateway, eBGP to metal1 (udn-bgp-demo)"),
    ("192.168.11.2/32", None, "active", None, "", "CRS354 vlan11 /32, EVPN peering address (udn-evpn-demo)"),
    ("192.168.90.1/24", None, "active", None, "", "CRS354 ether49 mgmt"),
    ("172.22.0.22/24", None, "deprecated", None, "", "CRS354 vlan100 address (disabled)"),
    ("172.22.0.3/24", None, "active", "vip", "", "metal1 provisioningIP (metal3 ironic)"),
    ("192.168.11.100/24", None, "active", "vip", "api.metal1.okd.marthy.xyz", "metal1 API VIP (keepalived)"),
    ("192.168.11.101/24", None, "active", "vip", "*.apps.metal1.okd.marthy.xyz", "metal1 ingress VIP (keepalived)"),
    ("192.168.10.20/24", None, "active", None, "sm4.marthy.xyz", "sm4 / nas k3s node, eBGP to CRS (AS65530)"),
    ("192.168.11.40/24", None, "active", None, "sm1.okd.marthy.xyz", "sm1 metal1 master eno1.11"),
    ("192.168.11.41/24", None, "active", None, "sm2.okd.marthy.xyz", "sm2 metal1 master eno1.11"),
    ("192.168.11.43/24", None, "active", None, "sm3.okd.marthy.xyz", "sm3 metal1 master eno1.11"),
    ("192.168.10.240/24", None, "active", None, "sm1.ipmi.marthy.xyz", "sm1 IPMI/BMC (CRS ether39)"),
    ("192.168.10.241/24", None, "active", None, "sm2.ipmi.marthy.xyz", "sm2 IPMI/BMC (CRS ether38)"),
    ("192.168.10.242/24", None, "active", None, "sm3.ipmi.marthy.xyz", "sm3 IPMI/BMC (CRS ether40)"),
    ("192.168.10.243/24", None, "active", None, "sm4.ipmi.marthy.xyz", "sm4 IPMI/BMC (CRS ether37)"),
    ("192.168.10.38/24", None, "active", None, "", "esxi-sm4: nested ESXi VM on sm4"),
    ("192.168.10.39/24", None, "reserved", None, "esxi-nuc01", "esxi-nuc01 (NUC11PAHi5) static lease, offline"),
    ("192.168.10.50/24", None, "reserved", None, "", "vCenter (unreachable)"),
    ("192.168.10.33/24", None, "active", None, "", "okd-pve Proxmox host (also .11.254), serves SCOS image :8080"),
    ("192.168.11.254/24", None, "active", None, "", "okd-pve Proxmox host vlan11"),
    ("192.168.20.1/24", None, "active", "vip", "pecs.marthy.xyz", "nas ingress-nginx-controller LB"),
    ("192.168.20.10/24", None, "active", "vip", "", "nas squid proxy LB (:3128, metal1 egress)"),
    ("192.168.216.1/24", None, "active", None, "", "GDL-Main back-to-home VPN"),
    ("192.168.192.4/24", "zerotier", "active", None, "", "GDL-Main zerotier1"),
    ("10.200.0.254/24", "metal1-udn", "active", None, "", "CRS354 vlan3000 gateway for demoevpn"),
]

ASNS = [(64501, "GDL routers (GDL-Main + CRS354, iBGP)"), (65530, "nas MetalLB (sm4)"), (65531, "metal1 (frr-k8s / MetalLB / UDN BGP)")]

STALE_DAYS = 7  # discovered IPs unseen this long become "deprecated"

# --------------------------------------------------------------------------- NetBox client

class NB:
    def __init__(self, url, token, dry):
        self.url, self.token, self.dry = url.rstrip("/"), token, dry
        self.ctx = ssl.create_default_context()
        self.stats = {}
        self.auth = ("Bearer " if token.startswith("nbt_") else "Token ") + token

    def req(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        r = urllib.request.Request(self.url + "/api/" + path, data=data, method=method, headers={
            "Authorization": self.auth, "Content-Type": "application/json", "Accept": "application/json"})
        try:
            with urllib.request.urlopen(r, context=self.ctx, timeout=60) as resp:
                raw = resp.read()
                return json.loads(raw) if raw else None
        except urllib.error.HTTPError as e:
            raise SystemExit(f"{method} {path} {body} -> {e.code} {e.read().decode()[:500]}")

    def find(self, ep, **q):
        if self.dry and 0 in q.values():  # depends on an object a dry run did not create
            return None
        qs = "&".join(f"{k}={urllib.parse.quote(str(v))}" for k, v in q.items())
        res = self.req("GET", f"{ep}/?{qs}&limit=2")["results"]
        return res[0] if res else None

    def upsert(self, ep, lookup, data, keep=()):
        obj = self.find(ep, **lookup)
        kind = ep.split("/")[-1]
        if obj is None:
            self.stats[kind + " created"] = self.stats.get(kind + " created", 0) + 1
            if self.dry:
                return {"id": 0, **data}
            return self.req("POST", ep + "/", data)
        patch = {}
        for k, v in data.items():
            if k in keep and obj.get(k):
                continue
            cur = obj.get(k)
            if isinstance(cur, dict):
                cur = cur.get("id", cur.get("value"))
            if k == "custom_fields":
                cur = {ck: (obj.get(k) or {}).get(ck) for ck in v}
                if cur == v:
                    continue
            if k == "tags":
                cur = sorted(t["id"] for t in obj.get("tags", []))
                v = sorted(set(cur) | set(t["id"] for t in v)) if not self.dry else cur
                v = [{"id": i} for i in v]
                if sorted(i["id"] for i in v) == cur:
                    continue
            if cur != v:
                patch[k] = v
        if patch:
            self.stats[kind + " updated"] = self.stats.get(kind + " updated", 0) + 1
            if not self.dry:
                return self.req("PATCH", f"{ep}/{obj['id']}/", patch)
        return obj

import urllib.parse  # noqa: E402

# --------------------------------------------------------------------------- RouterOS parsing

KV = re.compile(r"([a-z0-9.-]+)=(.*?)(?= [a-z0-9.-]+=|$)")

def ros_rows(path):
    rows = []
    for line in open(path, encoding="utf-8", errors="replace"):
        m = re.match(r"^\s*(\d+)\s+([A-Z]*)\s*(.*)$", line.rstrip("\n"))
        if not m:
            continue
        kv = dict(KV.findall(m.group(3)))
        kv["_flags"] = m.group(2)
        rows.append(kv)
    return rows

def router_facts(path, router):
    leases, arp, dns = [], [], []
    rows = json.load(open(path)) if path.endswith(".json") else ros_rows(path)
    for r in rows:
        if "server" in r and "mac-address" in r and "address" in r and "client-id" in r or ("server" in r and "status" in r and "mac-address" in r):
            leases.append({**r, "_router": router})
        elif "status" in r and "published" in r and r.get("mac-address"):
            if "C" in r["_flags"] or r.get("status") in ("reachable", "stale", "permanent", "delay"):
                arp.append({**r, "_router": router})
        elif r.get("type") == "A" and "address" in r and "name" in r:
            dns.append(r)
    return leases, arp, dns

# --------------------------------------------------------------------------- main

def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    d, dry = sys.argv[1], "--dry-run" in sys.argv
    today = datetime.date.today().isoformat()
    nb = NB(os.environ["NETBOX_URL"], os.environ["NETBOX_TOKEN"], dry)

    tag = nb.upsert("extras/tags", {"slug": "synced"}, {"name": "synced", "slug": "synced", "color": "2196f3",
                    "description": "Managed by scripts/netbox/sync.py"})
    dtag = nb.upsert("extras/tags", {"slug": "discovered"}, {"name": "discovered", "slug": "discovered", "color": "ff9800",
                     "description": "Seen in a DHCP lease or ARP table, not documented yet"})
    T, TD = [{"id": tag["id"]}], [{"id": tag["id"]}, {"id": dtag["id"]}]
    nb.upsert("extras/custom-fields", {"name": "last_seen"}, {
        "name": "last_seen", "label": "Last seen", "type": "date", "object_types": ["ipam.ipaddress"],
        "description": "Last day sync.py saw this IP in a DHCP lease or ARP table", "ui_editable": "hidden"})

    site = {s["slug"]: nb.upsert("dcim/sites", {"slug": s["slug"]}, {**s, "status": "active", "tags": T})["id"] for s in SITES}
    vrf = {v["name"]: nb.upsert("ipam/vrfs", {"name": v["name"]}, {**v, "enforce_unique": True, "tags": T})["id"] for v in VRFS}
    role = {slug: nb.upsert("ipam/roles", {"slug": slug}, {"name": name, "slug": slug, "tags": T})["id"] for slug, name in ROLES}
    rir = nb.upsert("ipam/rirs", {"slug": "private"}, {"name": "Private", "slug": "private", "is_private": True, "tags": T})["id"]
    for asn, desc in ASNS:
        nb.upsert("ipam/asns", {"asn": asn}, {"asn": asn, "rir": rir, "description": desc, "tags": T})

    vlan = {}
    for vid, name, s, r, desc in VLANS:
        vlan[vid] = nb.upsert("ipam/vlans", {"vid": vid, "site_id": site[s]}, {
            "vid": vid, "name": name, "site": site[s], "role": role[r], "status": "active", "description": desc, "tags": T})["id"]

    def scope(s):
        return {"scope_type": "dcim.site", "scope_id": site[s]} if s else {"scope_type": None, "scope_id": None}

    for p, s, v, vr, r, st, desc, pool, util in PREFIXES:
        look = {"prefix": p, **({"vrf_id": vrf[vr]} if vr else {"vrf_id": "null"})}
        nb.upsert("ipam/prefixes", look, {"prefix": p, **scope(s), "vlan": vlan.get(v), "vrf": vrf.get(vr),
                  "role": role[r], "status": st, "description": desc, "is_pool": pool, "mark_utilized": util, "tags": T})

    # metal1 UDN subnets + nas/metal1 live data
    def load(name):
        path = os.path.join(d, name)
        if not os.path.exists(path):
            print(f"WARN: {name} missing, skipped", file=sys.stderr)
            return []
        return json.load(open(path))

    udns = load("metal1-udn.json")
    for u in udns:
        net = u["spec"]["network"]
        for sub in (net.get("layer2") or net.get("layer3") or {}).get("subnets", []):
            sub = sub if isinstance(sub, str) else sub.get("cidr")
            nb.upsert("ipam/prefixes", {"prefix": sub, "vrf_id": vrf["metal1-udn"]}, {
                "prefix": sub, "vrf": vrf["metal1-udn"], "role": role["overlay"], "status": "active",
                "description": f"metal1 {u['kind']} {u['name']} ({net.get('topology')})", "tags": T})

    for start, end, vr, r, st, desc in RANGES:
        look = {"start_address": start, **({"vrf_id": vrf[vr]} if vr else {"vrf_id": "null"})}
        nb.upsert("ipam/ip-ranges", look, {"start_address": start, "end_address": end, "vrf": vrf.get(vr),
                  "role": role[r], "status": st, "description": desc, "tags": T})

    def ip(addr, vr=None, status="active", rl=None, dns="", desc="", tags=T, keep=(), cf=None):
        look = {"address": addr, **({"vrf_id": vrf[vr]} if vr else {"vrf_id": "null"})}
        body = {"address": addr, "vrf": vrf.get(vr), "status": status, "dns_name": dns, "description": desc[:200], "tags": tags}
        if cf:
            body["custom_fields"] = cf
        if rl:
            body["role"] = rl
        return nb.upsert("ipam/ip-addresses", look, body, keep=keep)

    documented = set()
    for a, vr, st, rl, dns, desc in IPS:
        ip(a, vr, st, rl, dns, desc)
        documented.add(a.split("/")[0])

    # mask of the most specific global prefix containing an address
    prefixes = [ipaddress.ip_network(p[0]) for p in PREFIXES if p[3] is None]
    def plen(a):
        best = None
        for n in prefixes:
            if ipaddress.ip_address(a) in n and (best is None or n.prefixlen > best.prefixlen):
                best = n
        return best.prefixlen if best else None

    # Kubernetes LoadBalancer IPs
    for ctx, cluster in (("metal1", "metal1"), ("sm4", "nas")):
        for s in load(f"{ctx}-lbsvc.json"):
            for a in s["ips"]:
                if a in documented:
                    continue
                ip(f"{a}/{plen(a) or 32}", None, "active", "vip", "", f"{cluster} LoadBalancer {s['ns']}/{s['name']}")
                documented.add(a)

    # RouterOS leases + ARP

    seen, routers_read = {}, 0
    for router in ("crs", "gdl"):
        path = next((p for p in (os.path.join(d, f"{router}.{ext}") for ext in ("json", "txt")) if os.path.exists(p)), None)
        if path is None:
            print(f"WARN: no dump for {router}, its leases/ARP are left alone", file=sys.stderr)
            continue
        routers_read += 1
        leases, arp, _ = router_facts(path, router)
        for l in leases:
            a = l.get("address", "")
            if not re.match(r"^\d+\.\d+\.\d+\.\d+$", a):
                continue
            name = l.get("host-name") or ""
            bits = [f"{'CRS354' if router == 'crs' else 'GDL-Main'} lease ({'dynamic' if 'D' in l['_flags'] else 'static'}, {l.get('status')})",
                    f"mac {l.get('mac-address')}"]
            if l.get("comment"):
                bits.insert(0, l["comment"])
            if name:
                bits.insert(0, name)
            seen.setdefault(a, {"desc": " - ".join(bits), "status": "deprecated" if "X" in l["_flags"] else ("active" if l.get("status") == "bound" else "reserved"),
                                "dns": name})
        for r in arp:
            a = r.get("address", "")
            if re.match(r"^\d+\.\d+\.\d+\.\d+$", a) and a not in seen:
                seen[a] = {"desc": f"ARP on {'CRS354' if router == 'crs' else 'GDL-Main'} {r.get('interface')} mac {r.get('mac-address')}",
                           "status": "active", "dns": ""}
    for a, info in sorted(seen.items(), key=lambda x: ipaddress.ip_address(x[0])):
        if a in documented:
            continue
        pl = plen(a)
        if pl is None:
            continue
        ip(f"{a}/{pl}", None, info["status"], None, re.sub(r"[^A-Za-z0-9.*-]", "-", info["dns"])[:255], info["desc"],
           tags=TD, keep=("description", "dns_name"), cf={"last_seen": today})

    # Discovered IPs nobody has seen for STALE_DAYS: mark deprecated (never deleted). Only when every
    # router was read, so an unreachable router does not age out its clients.
    if routers_read == 2:
        cutoff = (datetime.date.today() - datetime.timedelta(days=STALE_DAYS)).isoformat()
        url = "ipam/ip-addresses/?tag=discovered&status=active&status=reserved&limit=500"
        stale = []
        while url:
            page = nb.req("GET", url)
            stale += [o for o in page["results"] if o["address"].split("/")[0] not in seen.keys() | documented
                      and (o["custom_fields"].get("last_seen") or "0000") < cutoff]
            url = page["next"].split("/api/", 1)[1] if page["next"] else None
        for o in stale:
            nb.stats["ip-addresses deprecated"] = nb.stats.get("ip-addresses deprecated", 0) + 1
            if not dry:
                nb.req("PATCH", f"ipam/ip-addresses/{o['id']}/", {"status": "deprecated"})

    print(json.dumps(nb.stats, indent=1, sort_keys=True))


if __name__ == "__main__":
    main()
