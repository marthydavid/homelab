#!/usr/bin/env python3
"""Load the homelab hardware inventory into NetBox (idempotent, stdlib only).

Covers devices (servers, routers, switches, APs, UPS, spares), their CPUs, DIMMs, disks, GPUs and
add-in NICs as inventory items, physical interfaces with MACs, the cables to the CRS354, the
k3s/OKD clusters, and the primary/OOB IPs. The IP addresses themselves are created by sync.py;
this script only assigns them to interfaces, so run sync.py first.

Facts were read on 2026-12-23 from:
  - sm4: dmidecode, lsblk, lspci, ip link on the host
  - sm1-sm4: BMC Redfish (/redfish/v1/Systems/1/{Processors,Memory,EthernetInterfaces}); sm1-sm3 were
    powered off, so their disks are not visible there and come from the README (marked unverified)
  - CRS354, GDL-Main: /system routerboard, /system resource, /interface ethernet
  - everything else: the README hardware tables
Edit the tables below when hardware changes, then re-run.

Usage:
  NETBOX_URL=https://netbox.marthy.xyz NETBOX_TOKEN=... scripts/netbox/inventory.py [--dry-run]

Objects carry the tag "inventory". Existing objects are updated in place, nothing is deleted.
"""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sync import NB  # noqa: E402

SITE = "gdl"

MANUFACTURERS = ["Supermicro", "Intel", "MikroTik", "TP-Link", "Samsung", "Kingston", "Corsair", "Western Digital",
                 "Crucial", "LITE-ON", "NVIDIA", "Mellanox", "CyberPower", "Eaton", "Dell", "HP", "Raspberry Pi"]

# slug: (name, color)
ROLES = {
    "server": ("Server", "2196f3"), "router": ("Router", "f44336"), "switch": ("Switch", "ff9800"),
    "access-point": ("Access point", "9c27b0"), "ups": ("UPS", "795548"), "workstation": ("Workstation", "607d8b"),
    "sbc": ("Single-board computer", "8bc34a"),
}
ITEM_ROLES = {"cpu": ("CPU", "3f51b5"), "memory": ("Memory", "009688"), "disk": ("Disk", "ff5722"),
              "gpu": ("GPU", "4caf50"), "nic": ("NIC", "00bcd4")}

# slug: (name, manufacturer or None, description)
PLATFORMS = {
    "ubuntu-22-04": ("Ubuntu 22.04", None, "sm4: k3s (nas), ZFS"),
    "okd-4-22": ("OKD 4.22 (SCOS)", None, "metal1 nodes"),
    "routeros-7": ("RouterOS 7", "MikroTik", "long-term channel"),
    "proxmox-ve": ("Proxmox VE", None, ""),
    "esxi-8": ("VMware ESXi 8", None, ""),
}

# slug: (manufacturer, model, u_height, part_number, comments)
DEVICE_TYPES = {
    "x11scl-f": ("Supermicro", "X11SCL-F server", 1, "X11SCL-F", "https://www.supermicro.com/en/products/motherboard/X11SCL-F"),
    "x10sdv-6c-tln4f": ("Supermicro", "X10SDV-6C+-TLN4F server", 1, "X10SDV-6C+-TLN4F",
                        "https://www.supermicro.com/en/products/motherboard/X10SDV-6C+-TLN4F"),
    "x11scl-if": ("Supermicro", "X11SCL-IF server", 1, "X11SCL-IF", ""),
    "nuc11pahi5": ("Intel", "NUC 11 Performance NUC11PAHi5", 0, "NUC11PAHi5", ""),
    "crs354-48g-4s-2q-rm": ("MikroTik", "CRS354-48G-4S+2Q+RM", 1, "CRS354-48G-4S+2Q+RM",
                            "https://mikrotik.com/product/crs354_48g_4splus2qplusrm"),
    "hap-ax3": ("MikroTik", "hAP ax³", 0, "C53UiG+5HPaxD2HPaxD", "https://mikrotik.com/product/hap_ax3"),
    "hap-ac2": ("MikroTik", "hAP ac²", 0, "RBD52G-5HacD2HnD-TC", "https://mikrotik.com/product/hap_ac2"),
    "hap-ac3": ("MikroTik", "hAP ac³", 0, "RBD53iG-5HacD2HnD", "https://mikrotik.com/product/hap_ac3"),
    "wap-ax": ("MikroTik", "wAP ax", 0, "wAPG-5HaxD2HaxD", "https://mikrotik.com/product/wap_ax"),
    "t1600g-28ts": ("TP-Link", "T1600G-28TS", 1, "T1600G-28TS", ""),
    "tl-sg108pe": ("TP-Link", "TL-SG108PE", 0, "TL-SG108PE", ""),
    "tl-sg108e": ("TP-Link", "TL-SG108E", 0, "TL-SG108E", ""),
    "or1500erm1u": ("CyberPower", "OR1500ERM1U", 1, "OR1500ERM1U", "1500 VA / 900 W"),
    "5e650iusbdin": ("Eaton", "5E 650i USB DIN", 0, "5E650iUSBDIN", "650 VA / 360 W"),
    "z2-g4": ("HP", "Z2 Tower G4", 0, "", ""),
    "optiplex-3050": ("Dell", "OptiPlex 3050 Micro", 0, "", ""),
    "optiplex-3060": ("Dell", "OptiPlex 3060 Micro", 0, "", ""),
    "optiplex-3070": ("Dell", "OptiPlex 3070 Micro", 0, "", ""),
    "rpi-4b": ("Raspberry Pi", "Raspberry Pi 4 Model B", 0, "", ""),
    "rpi-3b-plus": ("Raspberry Pi", "Raspberry Pi 3 Model B+", 0, "", ""),
    "unknown-server": ("Supermicro", "Unknown server (to identify)", 0, "", "Placeholder: hardware not documented yet"),
}


def cpu(model, desc, mfr="Intel"):
    return ("cpu", "CPU0", mfr, model, "", desc)


def dimms(mfr, part, serials, size="32 GB", kind="DDR4", speed=""):
    slots = ["DIMMA1", "DIMMA2", "DIMMB1", "DIMMB2"]
    return [("memory", slot, mfr, part, sn, f"{size} {kind} {speed}".strip()) for slot, sn in zip(slots, serials)]


def eth(name, kind="1000base-t", mac=None, **kw):
    return {"name": name, "type": kind, "mac": mac, **kw}


UNVERIFIED = "per README, not verified (host powered off)"
ITEMS_X11 = [
    ("disk", "satadom", None, "SATA DOM 120 GB", "", f"boot; {UNVERIFIED}"),
    ("disk", "nvme0", None, "NVMe SSD 500 GB", "", UNVERIFIED),
    ("disk", "ssd0", None, "SATA SSD 1 TB", "", UNVERIFIED),
    ("disk", "ssd1", None, "SATA SSD 1 TB", "", UNVERIFIED),
    ("nic", "100G NIC", "Mellanox", "ConnectX dual-port 100G", "", "enp1s0f0np0/enp1s0f1np1, switchless ring, not cabled yet"),
]


def x11_ports(eno1, eno2, bmc_mac):
    return [
        eth("eno1", mac=eno1, description="VLAN 11 br-ex (eno1.11)"), eth("eno2", mac=eno2, description="PVID 100 provisioning"),
        eth("eno1.11", "virtual", parent="eno1", description="node IP"),
        eth("enp1s0f0np0", "100gbase-x-qsfp28", enabled=False), eth("enp1s0f1np1", "100gbase-x-qsfp28", enabled=False),
        eth("ipmi", mac=bmc_mac, mgmt_only=True, description="BMC"),
    ]


# name: dict(type, role, status, platform, serial, cluster, comments, interfaces, items, primary, oob)
DEVICES = {
    "sm1": dict(type="x11scl-f", role="server", status="offline", platform="okd-4-22", cluster="metal1",
                comments="metal1 master. Board UUID 2BD89400-F220-11E9-8000-AC1F6BF6414E, BIOS 2.7, BMC fw 01.74.17.",
                interfaces=x11_ports("ac:1f:6b:f6:41:4e", "ac:1f:6b:f6:41:4f", "3c:ec:ef:39:08:ee"),
                items=[cpu("Xeon E-2146G", "6C/12T 3.5 GHz")]
                + dimms("Kingston", "KHX2666C15/32GX", ["247CDAB4", "D9A50E11", "257CE225", "D9A50E6E"], speed="@2400")
                + ITEMS_X11, primary=("eno1.11", "192.168.11.40/24"), oob=("ipmi", "192.168.10.240/24")),
    "sm2": dict(type="x11scl-f", role="server", status="offline", platform="okd-4-22", cluster="metal1",
                comments="metal1 master. Board UUID 40F2FA00-F203-11E9-8000-AC1F6BF644B6, BIOS 2.7, BMC fw 01.74.17.",
                interfaces=x11_ports("ac:1f:6b:f6:44:b6", "ac:1f:6b:f6:44:b7", "3c:ec:ef:39:0a:25"),
                items=[cpu("Xeon E-2146G", "6C/12T 3.5 GHz")]
                + dimms("Kingston", "KF3200C16D4/32GX", ["F6955A02", "03D55D06", "EB9562D5", "02155809"], speed="@2400")
                + ITEMS_X11, primary=("eno1.11", "192.168.11.41/24"), oob=("ipmi", "192.168.10.241/24")),
    "sm3": dict(type="x11scl-f", role="server", status="offline", platform="okd-4-22", cluster="metal1",
                comments="metal1 master. Board UUID FC518200-90B2-11EA-8000-3CECEF28CF74, BIOS 2.7, BMC fw 01.74.17.",
                interfaces=x11_ports("3c:ec:ef:28:cf:74", "3c:ec:ef:28:cf:75", "ac:1f:6b:b8:65:a9"),
                items=[cpu("Xeon E-2146G", "6C/12T 3.5 GHz")]
                + dimms("Corsair", "CMK64GX4M2E3200C16", ["", "", "", ""], speed="@2133")
                + ITEMS_X11, primary=("eno1.11", "192.168.11.43/24"), oob=("ipmi", "192.168.10.242/24")),
    "sm4": dict(type="x10sdv-6c-tln4f", role="server", status="active", platform="ubuntu-22-04", cluster="nas",
                serial="ZM162S033911",
                comments="nas: k3s single node, ArgoCD hub, ZFS NAS. Kernel 5.15.0-208, BIOS 2.6 (2024-02-05), BMC fw 4.0.",
                interfaces=[
                    eth("eno1", mac="0c:c4:7a:c5:26:e6", lag="bond0"), eth("eno2", mac="0c:c4:7a:c5:26:e7", lag="bond0"),
                    eth("eno3", "10gbase-t", mac="0c:c4:7a:c5:27:ae", enabled=False, description="not cabled"),
                    eth("eno4", "10gbase-t", mac="0c:c4:7a:c5:27:af", enabled=False, description="not cabled"),
                    eth("bond0", "lag", mtu=9000, bridge="br0", description="802.3ad to CRS354 ether1/2"),
                    eth("br0", "bridge", mtu=9000, description="host bridge, PVID 10"),
                    eth("vlan9", "virtual", parent="bond0"),
                    eth("ipmi", mac="0c:c4:7a:c5:26:1f", mgmt_only=True, description="BMC"),
                ],
                items=[cpu("Xeon D-1528", "6C/12T 1.9 GHz (SoC)")]
                + dimms("Samsung", "M393A4K40BB1-CRC", ["35FDE533", "17797461", "35FDE140", "17798D78"],
                        kind="DDR4 RDIMM", speed="@2133")
                + [("disk", "sda", "LITE-ON", "LCH-256V2", "SD0F66157L2TH6610H38", "256 GB SATA SSD, boot"),
                   ("disk", "nvme0n1", "Samsung", "970 EVO Plus 500GB", "S4EVNF0M849893T", "500 GB NVMe"),
                   ("disk", "sdb", "Crucial", "CT1000MX500SSD1", "2112E58DC373", "1 TB SATA SSD, zpool ONETBSSD"),
                   ("disk", "sdc", "Western Digital", "WD40EFRX-68N", "WD-WCC7K4KDZACT", "4 TB, zpool zfs raidz1 (ata3)"),
                   ("disk", "sdd", "Western Digital", "WD40EFRX-68N", "WD-WCC7K5PPXC9T", "4 TB, zpool zfs raidz1"),
                   ("disk", "sde", "Western Digital", "WD40EFRX-68N", "WD-WCC7K7TX71CR", "4 TB, zpool zfs raidz1 (ata5)"),
                   ("disk", "sdf", "Western Digital", "WD40EFRX-68N", "WD-WCC7K1UANVEX", "4 TB, zpool zfs raidz1 (ata6)"),
                   ("gpu", "GPU0", "NVIDIA", "Quadro P2000", "", "GP106GL, 5 GB, nvidia-device-plugin"),
                   ("nic", "I350", "Intel", "I350 (onboard)", "", "2x 1G, eno1/eno2"),
                   ("nic", "X552", "Intel", "X552/X557-AT (SoC)", "", "2x 10GBASE-T, eno3/eno4")],
                primary=("br0", "192.168.10.20/24"), oob=("ipmi", "192.168.10.243/24")),
    "sm5": dict(type="x11scl-if", role="server", status="offline",
                comments="Not cabled (CRS bond sm5 on ether9/10 is down).",
                items=[cpu("Core i3-8100T", "4C/4T"),
                       ("memory", "RAM", None, "32 GB", "", "total, per README"),
                       ("disk", "boot", "Intel", "SSD 80 GB", "", "per README"),
                       ("disk", "ssd0", None, "SSD 250 GB", "", "per README"),
                       ("disk", "ssd1", None, "SSD 250 GB", "", "per README"),
                       ("disk", "ssd2", None, "SSD 250 GB", "", "per README")]),
    "nuc01": dict(type="nuc11pahi5", role="server", status="offline", platform="esxi-8",
                  comments="esxi-nuc01, static lease 192.168.10.39, offline. On the Eaton UPS.",
                  interfaces=[eth("eth0", "2.5gbase-t")],
                  items=[cpu("Core i5-1135G7", "4C/8T"),
                         ("memory", "RAM", None, "64 GB", "", "total, per README"),
                         ("disk", "ssd0", None, "SSD 1 TB", "", "per README"),
                         ("disk", "nvme0", None, "NVMe 1 TB", "", "per README")]),
    "okd-pve": dict(type="unknown-server", role="server", status="active", platform="proxmox-ve",
                    comments="Proxmox host for the metal1 install tooling, serves the SCOS image on :8080. "
                             "Hardware not documented: fill in the device type.",
                    interfaces=[eth("enp2s0")], primary=("enp2s0", "192.168.10.33/24")),
    "CRS354": dict(type="crs354-48g-4s-2q-rm", role="switch", status="active", platform="routeros-7", serial="HGW0ABP3F24",
                   comments="Server switch + homelab L3 (VLAN 10/11, BGP). RouterOS 7.24.8, firmware 7.16.2. "
                            "650 MHz MIPS 24Kc, 128 MiB RAM.",
                   interfaces=[eth(f"ether{i}") for i in range(1, 49)]
                   + [eth("ether49", "100base-tx", mac="f4:1e:57:21:d3:75", mgmt_only=True, description="mgmt 192.168.90.1")]
                   + [eth(f"sfp-sfpplus{i}", "10gbase-x-sfpp") for i in range(1, 5)]
                   + [eth(f"qsfpplus{q}-{i}", "40gbase-x-qsfpp" if i == 1 else "virtual") for q in (1, 2) for i in range(1, 5)]
                   + [eth("vlan10", "virtual"), eth("vlan11", "virtual")],
                   primary=("vlan10", "192.168.10.1/24")),
    "GDL-Main": dict(type="hap-ax3", role="router", status="active", platform="routeros-7", serial="HHA0AFE9697",
                     comments="Main GDL router, DHCP for 192.168.0.0/24. RouterOS 7.24.8, firmware 7.15.3. 4x ARM64, 1 GiB.",
                     interfaces=[eth("ether1", "2.5gbase-t", description="WAN")] + [eth(f"ether{i}") for i in range(2, 6)]
                     + [eth("bridge", "bridge")], primary=("bridge", "192.168.0.1/24")),
    "wap-ax-living": dict(type="wap-ax", role="access-point", status="active", comments="CAP, living room"),
    "wap-ax-corridor": dict(type="wap-ax", role="access-point", status="active", comments="CAP, corridor"),
    "hap-ac3-garage": dict(type="hap-ac3", role="access-point", status="active", comments="Wi-Fi, garage"),
    "hap-ac2-family": dict(type="hap-ac2", role="router", status="active", site="pcs", platform="routeros-7",
                           comments="Main router for the family site"),
    "hap-ac2-spare": dict(type="hap-ac2", role="router", status="inventory", comments="Not in use"),
    "T1600G-28TS": dict(type="t1600g-28ts", role="switch", status="active", comments="Distribution switch for end devices"),
    "SG108PE": dict(type="tl-sg108pe", role="switch", status="active", comments="PoE switch"),
    "SG108E": dict(type="tl-sg108e", role="switch", status="inventory", comments="Not in use"),
    "ups-main": dict(type="or1500erm1u", role="ups", status="active",
                     comments="Main UPS (NUT on sm4, driver not connected as of 2026-12-23)"),
    "ups-nuc": dict(type="5e650iusbdin", role="ups", status="active", comments="NUC UPS"),
    "hp-z2-1": dict(type="z2-g4", role="workstation", status="inventory",
                    items=[cpu("Pentium Gold G5400", "2C/4T"), ("memory", "RAM", None, "32 GB", "", "total"),
                           ("disk", "ssd0", None, "SSD 250 GB", "", "boot")]),
    "hp-z2-2": dict(type="z2-g4", role="workstation", status="inventory",
                    items=[cpu("Pentium Gold G5400", "2C/4T"), ("memory", "RAM", None, "32 GB", "", "total"),
                           ("disk", "ssd0", None, "SSD 250 GB", "", "boot")]),
    "dell01": dict(type="optiplex-3050", role="workstation", status="inventory", serial="790X2S2",
                   items=[cpu("Core i3-7100T", "2C/4T"), ("memory", "RAM", None, "32 GB DDR4", "", "total"),
                          ("disk", "ssd0", "Samsung", "PM87 256 GB", "", "boot"),
                          ("disk", "nvme0", "Western Digital", "SN580 1 TB", "", "")]),
    "dell02": dict(type="optiplex-3060", role="workstation", status="inventory", serial="J4QTGY2",
                   items=[cpu("Core i3-8100T", "4C/4T"), ("memory", "RAM", None, "8 GB DDR4", "", "total"),
                          ("disk", "nvme0", "Western Digital", "SN520 256 GB", "", "boot")]),
    "dell03": dict(type="optiplex-3070", role="workstation", status="inventory", serial="B9KG933",
                   items=[cpu("Core i3-9100T", "4C/4T"), ("memory", "RAM", None, "8 GB DDR4", "", "total"),
                          ("disk", "nvme0", "Samsung", "PM991 256 GB", "", "boot")]),
    **{f"rpi{i}": dict(type="rpi-4b", role="sbc", status="inventory",
                       items=[("memory", "RAM", None, mem, "", "onboard"), ("disk", "ssd0", None, "SSD 500 GB", "", "USB boot")])
       for i, mem in ((1, "8 GB"), (2, "8 GB"), (3, "4 GB"), (4, "4 GB"))},
    "rpi5": dict(type="rpi-3b-plus", role="sbc", status="inventory",
                 items=[("memory", "RAM", None, "1 GB", "", "onboard"), ("disk", "sd0", None, "SD 16 GB", "", "boot"),
                        ("disk", "hdd0", None, "HDD 320 GB", "", "")]),
}

# (device A, interface A, device B, interface B, label) - CRS354 port map from LLDP/ARP/DHCP, 2026-12-12
CABLES = [
    ("CRS354", "ether1", "sm4", "eno1", ""), ("CRS354", "ether2", "sm4", "eno2", ""),
    ("CRS354", "ether3", "sm2", "eno2", ""), ("CRS354", "ether4", "sm2", "eno1", ""),
    ("CRS354", "ether5", "sm1", "eno2", ""), ("CRS354", "ether6", "sm1", "eno1", ""),
    ("CRS354", "ether7", "sm3", "eno2", ""), ("CRS354", "ether8", "sm3", "eno1", ""),
    ("CRS354", "ether25", "okd-pve", "enp2s0", ""),
    ("CRS354", "ether37", "sm4", "ipmi", ""), ("CRS354", "ether38", "sm2", "ipmi", ""),
    ("CRS354", "ether39", "sm1", "ipmi", ""), ("CRS354", "ether40", "sm3", "ipmi", ""),
    ("CRS354", "ether48", "GDL-Main", "ether2", "uplink"),
]

CLUSTERS = {"nas": "k3s single node on sm4, ArgoCD hub", "metal1": "OKD 4.22 compact cluster on sm1-sm3"}


def slugify(s):
    return "".join(c if c.isalnum() else "-" for c in s.lower()).strip("-").replace("--", "-")


def main():
    dry = "--dry-run" in sys.argv
    nb = NB(os.environ["NETBOX_URL"], os.environ["NETBOX_TOKEN"], dry)
    tag = nb.upsert("extras/tags", {"slug": "inventory"}, {"name": "inventory", "slug": "inventory", "color": "673ab7",
                    "description": "Managed by scripts/netbox/inventory.py"})
    T = [{"id": tag["id"]}]

    site = {s: nb.find("dcim/sites", slug=s)["id"] for s in ("gdl", "pcs")}
    mfr = {m: nb.upsert("dcim/manufacturers", {"slug": slugify(m)}, {"name": m, "slug": slugify(m), "tags": T})["id"]
           for m in MANUFACTURERS}
    role = {s: nb.upsert("dcim/device-roles", {"slug": s}, {"name": n, "slug": s, "color": c, "tags": T})["id"]
            for s, (n, c) in ROLES.items()}
    irole = {s: nb.upsert("dcim/inventory-item-roles", {"slug": s}, {"name": n, "slug": s, "color": c, "tags": T})["id"]
             for s, (n, c) in ITEM_ROLES.items()}
    plat = {s: nb.upsert("dcim/platforms", {"slug": s}, {"name": n, "slug": s, "manufacturer": mfr.get(m),
                                                        "description": d, "tags": T})["id"]
            for s, (n, m, d) in PLATFORMS.items()}
    dtype = {s: nb.upsert("dcim/device-types", {"slug": s}, {
        "manufacturer": mfr[m], "model": model, "slug": s, "u_height": u, "part_number": pn, "comments": c,
        "is_full_depth": False, "tags": T})["id"] for s, (m, model, u, pn, c) in DEVICE_TYPES.items()}
    ctype = nb.upsert("virtualization/cluster-types", {"slug": "kubernetes"},
                      {"name": "Kubernetes", "slug": "kubernetes", "tags": T})["id"]
    cluster = {n: nb.upsert("virtualization/clusters", {"name": n}, {
        "name": n, "type": ctype, "status": "active", "scope_type": "dcim.site", "scope_id": site[SITE],
        "description": d, "tags": T})["id"] for n, d in CLUSTERS.items()}

    iface = {}  # (device, name) -> id
    for name, d in DEVICES.items():
        dev = nb.upsert("dcim/devices", {"name": name}, {
            "name": name, "device_type": dtype[d["type"]], "role": role[d["role"]], "site": site[d.get("site", SITE)],
            "status": d["status"], "platform": plat.get(d.get("platform")), "serial": d.get("serial", ""),
            "cluster": cluster.get(d.get("cluster")), "comments": d.get("comments", ""), "tags": T})
        did = dev["id"]

        # interfaces: LAGs and parents first
        ifs = sorted(d.get("interfaces", []), key=lambda i: (i["type"] not in ("lag",), "parent" in i or "lag" in i))
        for i in ifs:
            body = {"device": did, "name": i["name"], "type": i["type"], "enabled": i.get("enabled", True),
                    "mgmt_only": i.get("mgmt_only", False), "description": i.get("description", ""), "tags": T}
            if i.get("mtu"):
                body["mtu"] = i["mtu"]
            if i.get("lag"):
                body["lag"] = iface[(name, i["lag"])]
            if i.get("parent"):
                body["parent"] = iface[(name, i["parent"])]
            obj = nb.upsert("dcim/interfaces", {"device_id": did, "name": i["name"]}, body)
            iface[(name, i["name"])] = obj["id"]
            if i.get("mac") and not dry:
                mac = i["mac"].upper()
                m = nb.upsert("dcim/mac-addresses", {"mac_address": mac}, {
                    "mac_address": mac, "assigned_object_type": "dcim.interface", "assigned_object_id": obj["id"], "tags": T})
                if (obj.get("primary_mac_address") or {}).get("id") != m["id"]:
                    nb.req("PATCH", f"dcim/interfaces/{obj['id']}/", {"primary_mac_address": m["id"]})

        for i in ifs:  # bridge membership needs both ends to exist
            if i.get("bridge") and not dry:
                obj = nb.req("GET", f"dcim/interfaces/{iface[(name, i['name'])]}/")
                if (obj.get("bridge") or {}).get("id") != iface[(name, i["bridge"])]:
                    nb.req("PATCH", f"dcim/interfaces/{obj['id']}/", {"bridge": iface[(name, i["bridge"])]})

        for r, iname, m, part, sn, desc in d.get("items", []):
            nb.upsert("dcim/inventory-items", {"device_id": did, "name": iname}, {
                "device": did, "name": iname, "role": irole[r], "manufacturer": mfr.get(m), "part_id": part,
                "serial": sn, "description": desc, "discovered": False, "tags": T})

        # assign the IPs sync.py created, then set primary / OOB
        for key, field in (("primary", "primary_ip4"), ("oob", "oob_ip")):
            if not d.get(key) or dry:
                continue
            iname, addr = d[key]
            ip = nb.find("ipam/ip-addresses", address=addr, vrf_id="null")
            if ip is None:
                print(f"WARN: {addr} not in NetBox (run sync.py first), {name} {field} skipped", file=sys.stderr)
                continue
            ifid = iface[(name, iname)]
            if ip.get("assigned_object_id") != ifid:
                if ip.get("assigned_object_id"):
                    print(f"WARN: {addr} already assigned elsewhere, moving it to {name} {iname}", file=sys.stderr)
                nb.req("PATCH", f"ipam/ip-addresses/{ip['id']}/",
                       {"assigned_object_type": "dcim.interface", "assigned_object_id": ifid})
            if (dev.get(field) or {}).get("id") != ip["id"]:
                nb.req("PATCH", f"dcim/devices/{did}/", {field: ip["id"]})
                nb.stats[f"{field} set"] = nb.stats.get(f"{field} set", 0) + 1

    for da, ia, db, ib, label in CABLES:
        if dry:
            continue
        a, b = iface[(da, ia)], iface[(db, ib)]
        if nb.req("GET", f"dcim/interfaces/{a}/").get("cable") or nb.req("GET", f"dcim/interfaces/{b}/").get("cable"):
            continue
        nb.req("POST", "dcim/cables/", {
            "a_terminations": [{"object_type": "dcim.interface", "object_id": a}],
            "b_terminations": [{"object_type": "dcim.interface", "object_id": b}],
            "status": "connected", "label": label, "tags": T})
        nb.stats["cables created"] = nb.stats.get("cables created", 0) + 1

    import json
    print(json.dumps(nb.stats, indent=1, sort_keys=True))


if __name__ == "__main__":
    main()
