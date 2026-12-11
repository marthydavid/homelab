#!/usr/bin/env bash
# Deploys the EVPN experiment to metal1: checks the prerequisites, creates the VTEP interfaces on the nodes
# (nncp/up.yaml), then the temporary hub Application (hub/application.yaml), and waits until the VTEP, the
# route advertisement and the web pods are ready. It changes nothing on the CRS: that is scripts/crs.sh apply.
source "$(dirname "$0")/lib.sh"
here=$(cd "$(dirname "$0")/.." && pwd)

wait_for() { # wait_for <what> <seconds> <command...>
  local what=$1 secs=$2 deadline; shift 2
  deadline=$((SECONDS + secs))
  until "$@" >/dev/null 2>&1; do
    (( SECONDS < deadline )) || die "timed out after ${secs}s waiting for: $what"
    sleep 5
  done
  echo "ok  $what"
}

echo "== preflight"
hub get ns argocd >/dev/null || die "hub $HUB_CTX is not reachable"
mk get nodes >/dev/null || die "cluster $CLUSTER_CTX is not reachable"
hub -n argocd get application "$APP" >/dev/null 2>&1 && echo "note: Application $APP already exists, re-applying it"

net=$(mk get networks.operator.openshift.io cluster -o jsonpath='{.spec.defaultNetwork.ovnKubernetesConfig.routeAdvertisements}|{.spec.defaultNetwork.ovnKubernetesConfig.gatewayConfig.routingViaHost}|{.spec.defaultNetwork.ovnKubernetesConfig.gatewayConfig.ipForwarding}')
[[ "$net" == "Enabled|true|Global" ]] || die "Network/cluster has routeAdvertisements|routingViaHost|ipForwarding = '$net', EVPN needs 'Enabled|true|Global'.
EVPN on a primary user-defined network is only supported with local gateway mode. That setting is cluster-wide: it rolls ovnkube on
all nodes and changes how every pod leaves the cluster. It lives in its own PR (branch feat/okd-ovn-local-gateway, argocd/apps/okd/ovn-kubernetes-config);
merge it, let okd-ovn-kubernetes-config-metal1 sync and the rollout finish, then run this again."
for crd in vteps.k8s.ovn.org routeadvertisements.k8s.ovn.org nodenetworkconfigurationpolicies.nmstate.io; do
  mk get crd "$crd" >/dev/null 2>&1 || die "CRD $crd is missing"
done
unavail=$(mk -n openshift-ovn-kubernetes get ds ovnkube-node -o jsonpath='{.status.numberUnavailable}')
[[ -z "$unavail" || "$unavail" == 0 ]] || die "$unavail ovnkube-node pod(s) unavailable, wait for the rollout"
git ls-remote --exit-code --heads origin "$BRANCH" >/dev/null 2>&1 || die "branch $BRANCH is not on GitHub; the hub reads the manifests from there"
if [[ -z "$(crs '/routing/bgp/connection/print terse where comment=udn-evpn-demo' 2>/dev/null)" ]]; then
  echo "warning: the CRS has no udn-evpn-demo BGP connections yet; run scripts/crs.sh apply (the demo deploys, the checks in test.sh will fail)"
fi

echo "== VTEP interfaces on the nodes (nmstate)"
mk apply -f "$here/nncp/up.yaml"
sleep 10   # let nmstate move the policies out of a stale Available
mk wait --for=condition=Available nncp -l "$SEL" --timeout=300s

echo "== creating Application $APP on $HUB_CTX"
hub apply -f "$here/hub/application.yaml"
wait_for "Application $APP Synced/Healthy" 900 \
  bash -c "[[ \"\$(kubectl --context '$HUB_CTX' -n argocd get application '$APP' -o jsonpath='{.status.sync.status}/{.status.health.status}')\" == Synced/Healthy ]]"
wait_for "VTEP $VTEP Accepted (a node IP was found in 10.99.0.0/24 on every node)" 300 cond_true vteps.k8s.ovn.org "$VTEP" Accepted
wait_for "RouteAdvertisements $RA Accepted" 300 cond_true routeadvertisements.k8s.ovn.org "$RA" Accepted
mk -n "$NS" rollout status deploy/web --timeout=300s
echo "== up. Next: scripts/crs.sh apply (if not done), then scripts/test.sh"
