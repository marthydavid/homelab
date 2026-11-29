# demo/udn-bgp: CRS354 side of the metal1 BGP peering (RouterOS 7.24). Additive only: it adds two
# filter chains and three BGP connections, all tagged comment=udn-bgp-demo, and touches nothing else.
# Applied/removed by scripts/crs.sh; remove.rsc deletes exactly what this file adds.
#
# Policy:
#   from the nodes (AS 65531): accept only 10.100.0.0/16 and anything inside it, at most 64 routes
#   to the nodes:              advertise only the connected 192.168.10.0/24 (the client's subnet, so
#                              pods in the user-defined network can reply)
#   to GDL-Main (router-1):    nothing new; its output chain "output" does not accept BGP-learned routes
# eBGP on VLAN 11, directly connected (no multihop), no BFD, IPv4 only.

/routing/filter/rule
add chain=udn-bgp-in rule="if (dst in 10.100.0.0/16) { accept }" comment=udn-bgp-demo
add chain=udn-bgp-in rule="reject" comment=udn-bgp-demo
add chain=udn-bgp-out rule="if (afi ipv4 && dst in 192.168.10.0/24 && dst-len ==24) { accept }" comment=udn-bgp-demo
add chain=udn-bgp-out rule="reject" comment=udn-bgp-demo

/routing/bgp/connection
add name=udn-bgp-sm1 instance=bgp-instance-1 remote.address=192.168.11.40/32 remote.as=65531 local.address=192.168.11.1 local.role=ebgp connect=yes listen=yes routing-table=main templates=default as=64501 multihop=no use-bfd=no input.filter=udn-bgp-in input.limit-process-routes-ipv4=64 output.filter-chain=udn-bgp-out output.redistribute=connected output.network-blackhole=no comment=udn-bgp-demo
add name=udn-bgp-sm2 instance=bgp-instance-1 remote.address=192.168.11.41/32 remote.as=65531 local.address=192.168.11.1 local.role=ebgp connect=yes listen=yes routing-table=main templates=default as=64501 multihop=no use-bfd=no input.filter=udn-bgp-in input.limit-process-routes-ipv4=64 output.filter-chain=udn-bgp-out output.redistribute=connected output.network-blackhole=no comment=udn-bgp-demo
add name=udn-bgp-sm3 instance=bgp-instance-1 remote.address=192.168.11.43/32 remote.as=65531 local.address=192.168.11.1 local.role=ebgp connect=yes listen=yes routing-table=main templates=default as=64501 multihop=no use-bfd=no input.filter=udn-bgp-in input.limit-process-routes-ipv4=64 output.filter-chain=udn-bgp-out output.redistribute=connected output.network-blackhole=no comment=udn-bgp-demo
