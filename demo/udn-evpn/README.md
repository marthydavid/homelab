# demo/udn-evpn: a user-defined network carried over BGP EVPN/VXLAN

An experiment, not a recipe: does a primary Layer 2 `ClusterUserDefinedNetwork` on metal1 (OKD 4.22) with
`transport: EVPN` interoperate with a MikroTik CRS354 (RouterOS 7.24) as the other EVPN VTEP? Where
[demo/udn-bgp](../udn-bgp/README.md) advertises a routed subnet over plain BGP, this one stretches a Layer 2 segment: the
CRS ends up on the same Ethernet segment as the pods and pings them across a VXLAN tunnel.

```
 pod 10.200.0.x ─ node sm1..3 ═════ VXLAN/UDP 4789, VNI 10100 ═════ CRS vxlan-evpn ─ bridge VLAN 3000 ─ vlan3000 10.200.0.254/24
   (OVN, evpn0 = 10.99.0.n/32, the VTEP IP)                          (VTEP 192.168.11.2, software VXLAN)
        │
        └─ FRR ── eBGP, address-family l2vpn evpn, 192.168.11.n ↔ 192.168.11.2, AS 65531 ↔ 64501 ── CRS
```

Layer 2 (MAC-VRF, Type-2/3 routes) only. RouterOS 7.24's manual documents that flavour and shows no Type-5 /
IP-VRF configuration, so `ipVRF` is not set and nothing here routes between the segment and the rest of the network.

## Prerequisites (and why this is not a one-liner)

1. **Local gateway mode, cluster-wide.** EVPN on a primary CUDN is only supported with
   `gatewayConfig.routingViaHost: true` and `ipForwarding: Global`. metal1 runs `false` / unset. That is
   `argocd/apps/okd/ovn-kubernetes-config/network.yaml` on `main`, in its own PR (`feat/okd-ovn-local-gateway`): merging it rolls
   ovnkube on all three nodes and changes how every pod leaves the cluster. `up.sh` refuses to run without it.
   Re-run `demo/udn-bgp/scripts/test.sh` afterwards: its networks' traffic path changes with the gateway mode.
2. `routeAdvertisements: Enabled` (already on `main`), the nmstate operator (installed), bare metal (yes).
3. A CRS reachable over ssh with key auth, as for the other demo (`CRS_USER`, `CRS_ADDR`, `CRS_KEY`).

## What it creates

| Where | What |
|---|---|
| metal1 nodes | dummy interface `evpn0` with 10.99.0.1/2/3 /32 per node, the VTEP IPs (`nncp/up.yaml`, applied by `up.sh`, not by ArgoCD) |
| metal1, cluster | `VTEP/udn-evpn-demo` (Unmanaged, 10.99.0.0/24), `ClusterUserDefinedNetwork/demoevpn` (Layer 2, 10.200.0.0/24, `transport: EVPN`, macVRF VNI 10100, RT 64999:10100), `RouteAdvertisements/udn-evpn-demo` (`targetVRF: auto`, PodNetwork) |
| metal1, `openshift-frr-k8s` | `FRRConfiguration/udn-evpn-demo-crs`: neighbor 192.168.11.2, AS 64501, multihop |
| metal1, `demoevpn` | two nginx pods, spread over two nodes if possible |
| CRS354 | `192.168.11.2/32` on vlan11, static routes to 10.99.0.1-3, bridge VLAN 3000, `vxlan-evpn` (VNI 10100), `vlan3000` with 10.200.0.254/24, a `/routing/bgp/evpn` instance and three `afi=evpn` connections, all tagged `comment=udn-evpn-demo` (`crs/apply.rsc`) |

Nothing existing is edited: not the bridge, not the `udn-bgp-*` sessions or filter chains. The EVPN sessions use
a second CRS address (192.168.11.2) because RouterOS allows one BGP session per local/remote address pair and
the `.1` pair is taken.

## Order

1. Merge the gateway-mode PR and let `okd-ovn-kubernetes-config-metal1` sync (watch `oc get co network`, `oc -n openshift-ovn-kubernetes get ds`).
2. `scripts/crs.sh show`, then `scripts/crs.sh apply`: refuses if anything it would add already exists, exports a config backup to
   `~/.cache/udn-evpn-demo/`, imports `crs/apply.rsc`, and checks that every object is there.
3. `scripts/up.sh`: preflight, VTEP interfaces, the hub Application (reads this branch), waits for the VTEP, the
   route advertisement and the pods.
4. `scripts/test.sh`.
5. `scripts/down.sh` (also removes the VTEP interfaces from the nodes), then `scripts/crs.sh remove`. The gateway
   setting stays.

## Design decisions

- **VTEP IP on a dummy interface, not the node address.** sm3 also carries the API and ingress VIPs in 192.168.11.0/24, so
  "the node's address in that range" is ambiguous there, and a VTEP IP on a physical link vanishes with the link.
- **Route targets set explicitly on both ends** (64999:10100). Auto-derived they are `<AS>:<VNI>`, 65531:10100 on the nodes and
  64501:10100 on RouterOS, which never import each other.
- **`nexthop-choice=propagate`** so a route the CRS passes on keeps the originating node's VTEP IP as next hop. With next-hop-self every
  node would tunnel to the CRS for the others' pods and the CRS cannot forward between two of its VTEPs.
- **`output.remove-private-as=yes`**: the nodes share AS 65531, so a route going node A → CRS → node B carries 65531 and B drops it as a
  loop. 65531 is private and is stripped; the CRS's 64501 is not private and stays. frr-k8s has no `allowas-in`.
- **`hw=no`**: the CRS354 switch chip (98DX3257) can offload VXLAN, but only with a stand-alone routed Ethernet underlay, and the underlay
  here is `vlan11` on a bridge. Software VXLAN on a single 650 MHz MIPS core is fine for ping and curl, and nothing more.
- **`reservedSubnets: 10.200.0.240/28`** keeps pods off the CRS's address (10.200.0.254).

## What was and was not verified

Verified before writing (read-only, on the live cluster and CRS): the `VTEP` CRD and the CUDN `transport`/`evpn` fields exist; server-side
dry-runs of every manifest are accepted (CRD schema and CEL rules); every RouterOS property name in `crs/apply.rsc` exists on this CRS
(`/console/inspect`); 192.168.11.2, VLAN 3000, VNI 10100 and 10.99.0.0/24 are unused; the nmstate operator is installed.

Not verified, because it needs the live change: the whole RouterOS import (no dry-run exists), whether the nodes find their VTEP IP, the FRR
session, every item in `test.sh`. In particular open: whether RouterOS advertises its own bridge MAC (the CRS then relies on flooded ARP,
which works only while the segment's BUM traffic reaches the nodes), the next-hop reachability check on the multihop session, and how the
pod MTU (default 1400 for the Geneve case) compares with the 1450 the VXLAN leaves on a 1500 underlay.

## Known limits

- No traffic from outside the segment: without an IP-VRF the pods reach the rest of the network only through the cluster gateway, and replies
  from VLAN 10 would not come back the same way. Test from the CRS (`vlan3000`), not from the workstation.
- RouterOS has no ARP/ND suppression, and no ESI multihoming; `Managed` VTEP mode does not exist in 4.22; the VXLAN port is fixed at 4789;
  EVPN cannot be added to an existing CUDN (create a new one).
- The CRS must stay out of throughput tests, same as the other demo.
