#!/usr/bin/env bash
# Removes the experiment from metal1: deletes the temporary hub Application (its finalizer cascades to the
# namespace, the ClusterUserDefinedNetwork, the VTEP, the FRRConfiguration and the RouteAdvertisements), then
# removes the dummy VTEP interfaces from the nodes (nncp/down.yaml, state: absent, and only then deletes the
# policies, because deleting a policy alone would leave the interface behind).
# It does NOT touch the CRS (scripts/crs.sh remove) or the cluster-wide gateway setting (routingViaHost and
# ipForwarding stay as they are, managed from argocd/apps/okd). Refuses an Application not labelled as this demo.
source "$(dirname "$0")/lib.sh"
here=$(cd "$(dirname "$0")/.." && pwd)

label=$(hub -n argocd get application "$APP" -o jsonpath='{.metadata.labels.homelab/demo}' 2>/dev/null || true)
if [[ -z "$label" ]]; then
  echo "Application $APP does not exist on $HUB_CTX, checking for leftovers only"
elif [[ "$label" != udn-evpn ]]; then
  die "Application $APP is not labelled homelab/demo=udn-evpn, not deleting it"
else
  hub -n argocd delete application "$APP" --timeout=15m
fi

mk wait --for=delete "ns/$NS" --timeout=300s 2>/dev/null || true
mk wait --for=delete "clusteruserdefinednetworks.k8s.ovn.org/$CUDN" --timeout=120s 2>/dev/null || true
mk wait --for=delete "vteps.k8s.ovn.org/$VTEP" --timeout=120s 2>/dev/null || true

if [[ -n "$(mk get nncp -l "$SEL" -o name 2>/dev/null)" ]]; then
  echo "== removing the VTEP interfaces from the nodes"
  mk apply -f "$here/nncp/down.yaml"
  sleep 10
  mk wait --for=condition=Available nncp -l "$SEL" --timeout=300s
  mk delete nncp -l "$SEL" --wait=true
fi

left=$(mk get ns "$NS" --ignore-not-found -o name; mk get clusteruserdefinednetworks.k8s.ovn.org "$CUDN" --ignore-not-found -o name; \
  mk get vteps.k8s.ovn.org "$VTEP" --ignore-not-found -o name; mk get routeadvertisements.k8s.ovn.org "$RA" --ignore-not-found -o name; \
  mk -n openshift-frr-k8s get frrconfigurations.frrk8s.metallb.io udn-evpn-demo-crs --ignore-not-found -o name; \
  mk get nncp -l "$SEL" -o name)
[[ -z "$left" ]] || die "leftovers on $CLUSTER_CTX:"$'\n'"$left"
echo "== down. CRS side is still configured: scripts/crs.sh remove"
