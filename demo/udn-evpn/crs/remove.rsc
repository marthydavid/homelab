# Removes everything apply.rsc added (matched by comment=udn-evpn-demo), in dependency order: sessions and the
# EVPN instance first, then the address on vlan3000 before the VLAN interface, the VXLAN interface before the
# bridge VLAN it uses, the static routes and the extra vlan11 address last. Safe to run when only part of
# apply.rsc made it in: an empty [find] removes nothing.
/routing/bgp/connection remove [find comment=udn-evpn-demo]
/routing/bgp/evpn remove [find comment=udn-evpn-demo]
/ip/address remove [find comment=udn-evpn-demo]
/interface/vlan remove [find comment=udn-evpn-demo]
/interface/vxlan remove [find comment=udn-evpn-demo]
/interface/bridge/vlan remove [find comment=udn-evpn-demo]
/ip/route remove [find comment=udn-evpn-demo]
