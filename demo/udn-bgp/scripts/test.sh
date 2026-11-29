#!/usr/bin/env bash
# Asserts the demo end to end. Run from a host on VLAN 10 that routes through the CRS (the workstation):
#  1 the network and the route advertisement are Ready/Accepted
#  2 every node has an Established BGP session to the CRS, and the CRS sees three
#  3 the CRS learned 10.100.0.0/16, and does not pass it on to anyone
#  4 this host can curl the nginx pod's user-defined-network IP, so the reply path works
#  5 a pod on the default network cannot reach it (isolation)
# Exit code 0 only if every check passed.
source "$(dirname "$0")/lib.sh"

pass=0 failed=0
ok() { echo "PASS  $1"; pass=$((pass + 1)); }
bad() { echo "FAIL  $1${2:+ -- $2}"; failed=$((failed + 1)); }
cond() { mk get "$1" "$2" -o jsonpath="{.status.conditions[?(@.type==\"$3\")].status}" 2>/dev/null; }

echo "== 1 control plane objects"
[[ "$(cond clusteruserdefinednetworks.k8s.ovn.org "$CUDN" NetworkCreated)" == True ]] && ok "CUDN $CUDN: NetworkCreated" || bad "CUDN $CUDN: NetworkCreated"
[[ "$(cond routeadvertisements.k8s.ovn.org "$RA" Accepted)" == True ]] && ok "RouteAdvertisements $RA: Accepted" || bad "RouteAdvertisements $RA: Accepted"

echo "== 2 BGP sessions"
est=0 pods=0
while read -r pod; do
  [[ -n "$pod" ]] || continue
  pods=$((pods + 1))
  state=$(mk -n openshift-frr-k8s exec "$pod" -c frr -- vtysh -c "show bgp neighbor $PEER_IP json" 2>/dev/null |
    python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(next(iter(d.values())).get("bgpState",""))' 2>/dev/null || true)
  [[ "$state" == Established ]] && est=$((est + 1)) || echo "      $pod: ${state:-no neighbor}"
done < <(mk -n openshift-frr-k8s get pods -l app=frr-k8s -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
(( pods > 0 && est == pods )) && ok "FRR on $est/$pods nodes: $PEER_IP Established" || bad "FRR on nodes: $PEER_IP Established" "$est/$pods"
crs_est=$(crs '/routing/bgp/session/print terse where name~"udn-bgp"' 2>/dev/null | grep -c ' E name=udn-bgp' || true)
[[ "$crs_est" == 3 ]] && ok "CRS: 3 udn-bgp sessions Established" || bad "CRS: 3 udn-bgp sessions Established" "$crs_est"

echo "== 3 routes"
# count with grep -c, not grep -q: -q exits early and pipefail then reports the SIGPIPE as a failure
routes=$(crs "/ip/route/print terse where dst-address=$UDN_CIDR" 2>/dev/null | grep -c "dst-address=$UDN_CIDR" || true)
(( routes >= 1 )) && ok "CRS has $routes route(s) for $UDN_CIDR (one per advertising node)" || bad "CRS has a route for $UDN_CIDR"
leak=$(crs '/routing/bgp/advertisements/print terse' 2>/dev/null | grep 'dst=10\.100\.' || true)
[[ -z "$leak" ]] && ok "CRS advertises nothing from $UDN_CIDR" || bad "CRS advertises $UDN_CIDR onwards" "$leak"

echo "== 4 reachability from $(hostname)"
# status.podIP is the default-network address. The primary UDN shows up in the network-status annotation
# as interface ovn-udn1 (flagged "default": true because it is the primary network).
ip=$(mk -n "$DEMO_NS" get pod -l app=web -o jsonpath='{.items[0].metadata.annotations.k8s\.v1\.cni\.cncf\.io/network-status}' 2>/dev/null |
  python3 -I -c 'import json,sys
for n in json.load(sys.stdin):
    if str(n.get("interface","")).startswith("ovn-udn"):
        print(n["ips"][0]); break' 2>/dev/null || true)
if [[ -z "$ip" ]]; then
  bad "web pod has an IP on the user-defined network" "network-status annotation has no ovn-udn interface"
else
  ok "web pod IP on the user-defined network: $ip"
  body=$(curl -fsS --max-time 5 "http://$ip:$WEB_PORT/" 2>&1 || true)
  [[ "$body" == *demoudn* ]] && ok "curl http://$ip:$WEB_PORT/ -> '${body//$'\n'/}'" || bad "curl http://$ip:$WEB_PORT/" "$body"

  echo "== 5 isolation"
  # a failing exec (no pod, no tool) must not pass as isolation, so prove the control pod works first
  if ! mk -n "$CTRL_NS" exec deploy/control -- true >/dev/null 2>&1; then
    bad "control pod in $CTRL_NS is usable" "kubectl exec failed, isolation not tested"
  elif mk -n "$CTRL_NS" exec deploy/control -- wget -q -T 3 -O /dev/null "http://$ip:$WEB_PORT/" >/dev/null 2>&1; then
    bad "default-network pod must NOT reach $ip" "it did"
  else
    ok "default-network pod cannot reach $ip (control pod works, wget times out)"
  fi
fi

echo "== $pass passed, $failed failed"
(( failed == 0 ))
