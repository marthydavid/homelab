#!/usr/bin/env bash
# Removes the demo from metal1: deletes the temporary hub Application, whose finalizer cascades to the
# namespaces, the ClusterUserDefinedNetwork, the FRRConfiguration and the RouteAdvertisements.
# It does NOT touch Network/cluster (routeAdvertisements stays Enabled, managed from argocd/apps/okd)
# or the CRS (use scripts/crs.sh remove). Refuses an Application that is not labelled as this demo.
source "$(dirname "$0")/lib.sh"

label=$(hub -n argocd get application "$APP" -o jsonpath='{.metadata.labels.homelab/demo}' 2>/dev/null || true)
if [[ -z "$label" ]]; then
  echo "Application $APP does not exist on $HUB_CTX, checking for leftovers only"
elif [[ "$label" != udn-bgp ]]; then
  die "Application $APP is not labelled homelab/demo=udn-bgp, not deleting it"
else
  hub -n argocd delete application "$APP" --timeout=15m
fi

for ns in "$DEMO_NS" "$CTRL_NS"; do
  mk wait --for=delete "ns/$ns" --timeout=300s 2>/dev/null || true
done
mk wait --for=delete "clusteruserdefinednetworks.k8s.ovn.org/$CUDN" --timeout=120s 2>/dev/null || true
# the /28 networks (manifests/subnets28.yaml), found by label
mk wait --for=delete ns -l "$SMALL_SEL" --timeout=300s 2>/dev/null || true
mk wait --for=delete clusteruserdefinednetworks.k8s.ovn.org -l "$SMALL_SEL" --timeout=120s 2>/dev/null || true

left=$(mk get ns "$DEMO_NS" "$CTRL_NS" --ignore-not-found -o name; mk get clusteruserdefinednetworks.k8s.ovn.org "$CUDN" --ignore-not-found -o name; \
  mk get ns,clusteruserdefinednetworks.k8s.ovn.org -l "$SMALL_SEL" --ignore-not-found -o name; \
  mk get routeadvertisements.k8s.ovn.org "$RA" --ignore-not-found -o name; mk -n openshift-frr-k8s get frrconfigurations.frrk8s.metallb.io udn-bgp-demo-crs --ignore-not-found -o name)
[[ -z "$left" ]] || die "leftovers on $CLUSTER_CTX:"$'\n'"$left"
echo "== down. CRS peering is still configured: scripts/crs.sh remove"
