# For a CRS that already has an older apply.rsc (10.100.0.0/16 only): accept 10.101.0.0/16 as well, the
# parent range of the three /28 networks. One additive rule, placed in front of the closing reject of the
# chain, tagged comment=udn-bgp-demo so remove.rsc takes it out with everything else. A fresh apply.rsc
# already contains it. Run by `scripts/crs.sh widen`, which backs the config up first.
/routing/filter/rule
add chain=udn-bgp-in rule="if (dst in 10.101.0.0/16) { set bgp-communities no-advertise; accept }" comment=udn-bgp-demo place-before=[find chain=udn-bgp-in rule=reject]
