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
# status.podIP is the default-network address. The primary UDN shows up in the network-status annotation
# as interface ovn-udn1 (flagged "default": true because it is the primary network).
udn_ip() {
  mk -n "$1" get pod -l app=web -o jsonpath='{.items[0].metadata.annotations.k8s\.v1\.cni\.cncf\.io/network-status}' 2>/dev/null |
    python3 -I -c 'import json,sys
for n in json.load(sys.stdin):
    if str(n.get("interface","")).startswith("ovn-udn"):
        print(n["ips"][0]); break' 2>/dev/null || true
}
in_cidr() { python3 -I -c 'import ipaddress,sys; sys.exit(0 if ipaddress.ip_address(sys.argv[1]) in ipaddress.ip_network(sys.argv[2]) else 1)' "$1" "$2"; }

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
leak=$(crs '/routing/bgp/advertisements/print terse' 2>/dev/null | grep -E 'dst=10\.10[01]\.' || true)
[[ -z "$leak" ]] && ok "CRS advertises nothing from $UDN_CIDR or $SMALL_CIDR" || bad "CRS advertises $UDN_CIDR or $SMALL_CIDR onwards" "$leak"

echo "== 4 reachability from $(hostname)"
ip=$(udn_ip "$DEMO_NS")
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

echo "== 6 the /28 networks ($SMALL_SEL)"
# each: network created, the CRS has its /28, the pod got an address inside the /28, curl works, and a
# default-network pod cannot reach it. A missing route usually means 'scripts/crs.sh widen' has not been run.
small=$(mk get clusteruserdefinednetworks.k8s.ovn.org -l "$SMALL_SEL" -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)
if [[ -z "$small" ]]; then
  bad "no ClusterUserDefinedNetwork labelled $SMALL_SEL" "is manifests/subnets28.yaml synced?"
fi
mapfile -t small_names <<<"$small"   # an array, not 'while read': the ssh inside crs() would eat the rest of stdin
for name in "${small_names[@]}"; do
  [[ -n "$name" ]] || continue
  cidr=$(mk get clusteruserdefinednetworks.k8s.ovn.org "$name" -o jsonpath='{.spec.network.layer2.subnets[0]}' 2>/dev/null || true)
  [[ "$(cond clusteruserdefinednetworks.k8s.ovn.org "$name" NetworkCreated)" == True ]] && ok "$name ($cidr): NetworkCreated" || bad "$name ($cidr): NetworkCreated"
  r=$(crs "/ip/route/print terse where dst-address=$cidr" 2>/dev/null | grep -c "dst-address=$cidr" || true)
  (( r >= 1 )) && ok "$name: CRS has $r route(s) for $cidr" || bad "$name: CRS has a route for $cidr" "scripts/crs.sh widen not run yet?"
  sip=$(udn_ip "$name")
  if [[ -z "$sip" ]]; then
    bad "$name: web pod has an IP on its network" "no ovn-udn interface in the network-status annotation"
    continue
  fi
  in_cidr "$sip" "$cidr" && ok "$name: web pod $sip is inside $cidr" || bad "$name: web pod $sip is inside $cidr"
  if (( r >= 1 )); then
    code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "http://$sip:$WEB_PORT/" 2>&1 || true)
    [[ "$code" == 200 ]] && ok "$name: curl http://$sip:$WEB_PORT/ -> 200" || bad "$name: curl http://$sip:$WEB_PORT/" "$code"
  fi
  if ! mk -n "$CTRL_NS" exec deploy/control -- true >/dev/null 2>&1; then
    bad "$name: control pod in $CTRL_NS is usable" "kubectl exec failed, isolation not tested"
  elif mk -n "$CTRL_NS" exec deploy/control -- wget -q -T 3 -O /dev/null "http://$sip:$WEB_PORT/" >/dev/null 2>&1; then
    bad "$name: default-network pod must NOT reach $sip" "it did"
  else
    ok "$name: default-network pod cannot reach $sip"
  fi
done

echo "== $pass passed, $failed failed"
(( failed == 0 ))
