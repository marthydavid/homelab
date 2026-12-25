#!/usr/bin/env bash
# Deploys the demo to metal1 through the ArgoCD hub: checks the prerequisites, creates the temporary
# Application (hub/application.yaml) and waits until it is Synced/Healthy and the web pod is ready.
source "$(dirname "$0")/lib.sh"
here=$(cd "$(dirname "$0")/.." && pwd)

echo "== preflight"
hub -n argocd get application "$APP" >/dev/null 2>&1 && echo "note: Application $APP already exists, re-applying it"
hub get ns argocd >/dev/null || die "hub $HUB_CTX is not reachable"
mk get nodes >/dev/null || die "cluster $CLUSTER_CTX is not reachable"

ra=$(mk get networks.operator.openshift.io cluster -o jsonpath='{.spec.defaultNetwork.ovnKubernetesConfig.routeAdvertisements}')
[[ "$ra" == Enabled ]] || die "Network/cluster routeAdvertisements is '${ra:-unset}', not Enabled. Merge the okd-ovn-kubernetes-config PR and let ArgoCD sync okd-ovn-kubernetes-config-metal1 first (it rolls ovnkube on all nodes)."
mk get crd routeadvertisements.k8s.ovn.org >/dev/null 2>&1 || die "RouteAdvertisements CRD is missing: the ovnkube rollout has not finished"
unavail=$(mk -n openshift-ovn-kubernetes get ds ovnkube-node -o jsonpath='{.status.numberUnavailable}')
[[ -z "$unavail" || "$unavail" == 0 ]] || die "$unavail ovnkube-node pod(s) unavailable, wait for the rollout"
git ls-remote --exit-code --heads origin "$BRANCH" >/dev/null 2>&1 || die "branch $BRANCH is not on GitHub; the hub reads the manifests from there"
if [[ -z "$(crs '/routing/bgp/connection/print terse where comment=udn-bgp-demo' 2>/dev/null)" ]]; then
  echo "warning: the CRS has no udn-bgp-demo BGP connections yet; run scripts/crs.sh apply (the demo deploys, the BGP checks in test.sh will fail)"
fi

echo "== creating Application $APP on $HUB_CTX"
hub apply -f "$here/hub/application.yaml"

echo "== waiting for Synced/Healthy (up to 15 min)"
deadline=$((SECONDS + 900))
until [[ "$(hub -n argocd get application "$APP" -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null)" == "Synced/Healthy" ]]; do
  (( SECONDS < deadline )) || die "Application $APP is not Synced/Healthy after 15 minutes: hub -n argocd get application $APP -o yaml"
  sleep 10
done
mk -n "$DEMO_NS" rollout status deploy/web --timeout=300s
mk -n "$CTRL_NS" rollout status deploy/control --timeout=300s
echo "== up. Next: scripts/test.sh"
