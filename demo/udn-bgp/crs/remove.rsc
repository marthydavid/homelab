# Removes everything apply.rsc added (matched by comment=udn-bgp-demo). Connections first, then the
# filter rules they reference.
/routing/bgp/connection remove [find comment=udn-bgp-demo]
/routing/filter/rule remove [find comment=udn-bgp-demo]
