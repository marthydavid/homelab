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
   **Side effect on [demo/udn-bgp](../udn-bgp/README.md):** with local gateway mode, `curl` from outside the cluster to that
   demo's pod over the CRS route stops working (see "Side effect: plain-BGP demo" below).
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

Run live on 2026-11-29 (metal1 OKD 4.22, CRS354 RouterOS 7.24.7), in the order of "Order" above: **`test.sh` 16 passed, 0 failed**. That covers
the VTEP, route advertisement and CUDN conditions, an Established l2vpn-evpn session on every node and on the CRS (three sessions; the next
hop over the multihop session resolves), three remote VTEPs and the IMET routes on the CRS, `ping` from the CRS to both pods across the VXLAN,
and pod to pod between two nodes. The RouterOS import loaded cleanly and left the existing `udn-bgp-*`, `bgp1` and `router-1` sessions
Established; the CRS stayed around 28 % CPU.

Checked beyond `test.sh`:
- **RouterOS does not advertise its own MAC.** FRR's Type-2 table holds only the pods' MACs, none for `vlan3000`. A pod reaches 10.200.0.254
  anyway (3/3 replies, neighbour entry = the CRS MAC), so its ARP request must reach the CRS by flooding over the IMET routes. The CRS in turn
  receives MAC+IP (Type-2) routes for both pods.
- **MTU.** The pods use 1400 on `eth0` and `ovn-udn1`, which fits under the 1450 a VXLAN leaves on a 1500 underlay. `ping ... do-not-fragment`
  from the CRS passes at 1400 and fails at 1422: the limit is the pods' MTU, nothing is lost in the tunnel. `vlan3000` on the CRS is 1500, so a
  CRS-sourced packet above 1400 is dropped, not fragmented.
- The first `test.sh` run showed one FAIL, a bug in the test: FRR prints `peers` at the top level of `show bgp l2vpn evpn summary json`, and
  the parser expected it one level down. Fixed; the sessions were Established.

Before the live run (read-only): the `VTEP` CRD and the CUDN `transport`/`evpn` fields exist; server-side dry-runs of every manifest are
accepted; every RouterOS property name in `crs/apply.rsc` exists on this CRS (`/console/inspect`); 192.168.11.2, VLAN 3000, VNI 10100 and
10.99.0.0/24 were unused; the nmstate operator is installed.

Not exercised: removal. `down.sh` and `crs.sh remove` have not been run against this live state yet.

## Side effect: plain-BGP demo

Merging the local-gateway PR (`routingViaHost: true`, `ipForwarding: Global`, cluster-wide) took `demo/udn-bgp/scripts/test.sh` from 21 passed / 4
failed (the four are the unrelated, still-pending `crs.sh widen`) to 20 / 5. The new failure is section 4: `curl http://10.100.0.4:8080/` from
the workstation, through the CRS route to the pod, is reset by the peer (12 of 12 attempts). Control-plane checks, the BGP sessions, the
routes and the isolation checks still pass, and this EVPN network is unaffected (its path is VXLAN, not the host).

What the packet captures on the nodes show: the TCP handshake completes; the pod then receives the client's ACK and request and answers, and
none of the pod's packets after the SYN-ACK leave through `ovn-k8s-mp1`; instead an RST with the client's address appears on the pod's veth.
It is not the asymmetric path: a temporary pod on sm1, the node the CRS picks as next hop, so request and reply use the same node, failed the same
way (and was deleted afterwards). The UDN's logical switch carries no reject ACL (only `allow-related` from the management port and `pass`
within 10.100.0.0/16). **Root cause not found.** Related reports exist upstream for local gateway mode with Layer 2 primary UDNs
(e.g. [OCPBUGS-59644](https://issues.redhat.com/browse/OCPBUGS-59644), [FDP-646](https://issues.redhat.com/browse/FDP-646)); they were not
read in full and are leads, not a diagnosis.

Consequence: on this cluster the plain-BGP demo's external-curl check and this EVPN experiment are mutually exclusive until that is solved or
the gateway mode is reverted (`routingViaHost: false`, `ipForwarding: Restricted`; tear this experiment down first, it needs local gateway
mode).

## Known limits

- No traffic from outside the segment: without an IP-VRF the pods reach the rest of the network only through the cluster gateway, and replies
  from VLAN 10 would not come back the same way. Test from the CRS (`vlan3000`), not from the workstation.
- Keep CRS-sourced traffic at or below 1400 bytes (the pods' MTU); `vlan3000` is 1500 and does not clamp.
- RouterOS has no ARP/ND suppression, no Type-2 advertisement of its own MAC (it relies on flooded ARP) and no ESI multihoming; `Managed` VTEP mode does not exist in 4.22; the VXLAN port is fixed at 4789;
  EVPN cannot be added to an existing CUDN (create a new one).
- The CRS must stay out of throughput tests, same as the other demo.
