# demo/udn-evpn: CRS354 side of the EVPN experiment (RouterOS 7.24). Additive only, every object is tagged
# comment=udn-evpn-demo, nothing existing is edited: not the bridge, not the udn-bgp-* sessions, not the
# udn-bgp-in/out filter chains. Applied/removed by scripts/crs.sh; remove.rsc deletes exactly what this adds.
#
# Layer 2 EVPN (MAC-VRF), VNI 10100, bridged into a new VLAN 3000 of the existing vlan-filtering bridge:
#
#   pod 10.200.0.x ─ node (VTEP 10.99.0.n) ══ VXLAN/4789 ══ CRS vxlan-evpn (VTEP 192.168.11.2) ─ bridge VLAN 3000 ─ vlan3000 10.200.0.254/24
#                         └──── eBGP, afi=evpn, 192.168.11.n <-> 192.168.11.2, AS 65531 <-> 64501 ─────┘
#
# Decisions:
# - 192.168.11.2/32 on vlan11: a second CRS address, so the EVPN sessions do not collide with the existing
#   .1 sessions (one BGP session per local/remote pair). It is also the CRS's VTEP address.
# - Static routes to the nodes' VTEP IPs (10.99.0.n/32 via the node): the EVPN-only sessions carry no IPv4
#   unicast, so nothing else teaches the CRS where the VTEPs are.
# - multihop=yes: the EVPN next hop is the VTEP IP, which is not on the link.
# - nexthop-choice=propagate: keep the originating node's VTEP IP as next hop when a route goes on to
#   another node. With the default (next hop = self) every node would tunnel to the CRS for the others'
#   pods, and the CRS cannot forward between two of its own VTEPs (split horizon).
# - output.remove-private-as=yes: the nodes share AS 65531, so a route the CRS passes from node A to node B
#   has 65531 in its AS path and B drops it (loop prevention). 65531 is a private AS, so it is stripped
#   here; the CRS's own 64501 is not private and stays.
# - route targets 64999:10100 on both ends, see manifests/cudn.yaml (the auto-derived ones differ per AS).
# - hw=no and l3-hw-offloading=no: the CRS354's switch chip can offload VXLAN, but only with a stand-alone
#   routed Ethernet underlay (no bridge/VLAN underlay), and the underlay here is vlan11. Software
#   VXLAN on one 650 MHz MIPS core is fine for ping/curl and nothing else.
# - learning=no: the MACs come from EVPN Type-2 routes.
# - VLAN 3000 and 10.200.0.254 sit in a segment that exists only inside this VXLAN. The CRS is thereby a
#   host on the pods' Layer 2 network, and /ping from the CRS is the data-plane test.
#
# NOT verified before writing: this was written from the RouterOS 7.24 manual and `/console/inspect`
# (every property name below exists on this CRS), not run. Back up first (crs.sh apply does).

/ip/address
add address=192.168.11.2/32 interface=vlan11 comment=udn-evpn-demo

/ip/route
add dst-address=10.99.0.1/32 gateway=192.168.11.40 comment=udn-evpn-demo
add dst-address=10.99.0.2/32 gateway=192.168.11.41 comment=udn-evpn-demo
add dst-address=10.99.0.3/32 gateway=192.168.11.43 comment=udn-evpn-demo

/interface/bridge/vlan
add bridge=bridge vlan-ids=3000 tagged=bridge comment=udn-evpn-demo

/interface/vxlan
add name=vxlan-evpn vni=10100 bridge=bridge bridge-pvid=3000 learning=no local-address=192.168.11.2 hw=no comment=udn-evpn-demo

/interface/vlan
add name=vlan3000 interface=bridge vlan-id=3000 l3-hw-offloading=no comment=udn-evpn-demo

/ip/address
add address=10.200.0.254/24 interface=vlan3000 comment=udn-evpn-demo

/routing/bgp/evpn
add instance=bgp-instance-1 name=udn-evpn-demo vni=10100 import.route-targets=64999:10100 export.route-targets=64999:10100 comment=udn-evpn-demo

/routing/bgp/connection
add name=udn-evpn-sm1 instance=bgp-instance-1 afi=evpn remote.address=192.168.11.40/32 remote.as=65531 local.address=192.168.11.2 local.role=ebgp connect=yes listen=yes routing-table=main templates=default as=64501 multihop=yes nexthop-choice=propagate output.remove-private-as=yes use-bfd=no comment=udn-evpn-demo
add name=udn-evpn-sm2 instance=bgp-instance-1 afi=evpn remote.address=192.168.11.41/32 remote.as=65531 local.address=192.168.11.2 local.role=ebgp connect=yes listen=yes routing-table=main templates=default as=64501 multihop=yes nexthop-choice=propagate output.remove-private-as=yes use-bfd=no comment=udn-evpn-demo
add name=udn-evpn-sm3 instance=bgp-instance-1 afi=evpn remote.address=192.168.11.43/32 remote.as=65531 local.address=192.168.11.2 local.role=ebgp connect=yes listen=yes routing-table=main templates=default as=64501 multihop=yes nexthop-choice=propagate output.remove-private-as=yes use-bfd=no comment=udn-evpn-demo
