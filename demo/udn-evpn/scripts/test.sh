#!/usr/bin/env bash
# Asserts the experiment end to end. Run from a host that can ssh to the CRS and reach the cluster:
#  1 the VTEP interfaces, the VTEP, the route advertisement and the EVPN network are ready
#  2 every node has an Established l2vpn-evpn session to the CRS and knows VNI 10100
#  3 the CRS sees three sessions, three remote VTEPs and IMET routes (EVPN Type-3)
#  4 data plane: the CRS, a host on the pods' Layer 2 segment (vlan3000), pings every pod across the VXLAN
#  5 pod to pod across two nodes: VXLAN node to node, with the routes learned through the CRS
# Exit code 0 only if every check passed. A skipped check is printed as SKIP and is not a failure.
source "$(dirname "$0")/lib.sh"

pass=0 failed=0 skipped=0
ok() { echo "PASS  $1"; pass=$((pass + 1)); }
bad() { echo "FAIL  $1${2:+ -- $2}"; failed=$((failed + 1)); }
skip() { echo "SKIP  $1${2:+ -- $2}"; skipped=$((skipped + 1)); }

echo "== 1 control plane objects"
nncp_ok=$(mk get nncp -l "$SEL" -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Available")].status}{"\n"}{end}' 2>/dev/null | grep -c True || true)
[[ "$nncp_ok" == 3 ]] && ok "VTEP dummy interfaces: 3/3 NodeNetworkConfigurationPolicies Available" || bad "VTEP dummy interfaces Available" "$nncp_ok/3"
cond_true vteps.k8s.ovn.org "$VTEP" Accepted && ok "VTEP $VTEP: Accepted" || bad "VTEP $VTEP: Accepted" "is there a 10.99.0.x address on every node?"
cond_true routeadvertisements.k8s.ovn.org "$RA" Accepted && ok "RouteAdvertisements $RA: Accepted" || bad "RouteAdvertisements $RA: Accepted"
reasons=$(mk get clusteruserdefinednetworks.k8s.ovn.org "$CUDN" -o jsonpath='{range .status.conditions[*]}{.type}={.status}/{.reason}{"\n"}{end}' 2>/dev/null || true)
[[ "$(grep -c EVPNTransportAccepted <<<"$reasons" || true)" -ge 1 ]] && ok "CUDN $CUDN: EVPNTransportAccepted" || bad "CUDN $CUDN: EVPNTransportAccepted" "$(tr '\n' ' ' <<<"$reasons")"

echo "== 2 BGP and EVPN on the nodes"
mapfile -t frr_pods < <(mk -n openshift-frr-k8s get pods -l app=frr-k8s -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
est=0 vni=0 pods=0
for pod in "${frr_pods[@]}"; do
  [[ -n "$pod" ]] || continue
  pods=$((pods + 1))
  state=$(mk -n openshift-frr-k8s exec "$pod" -c frr -- vtysh -c "show bgp l2vpn evpn summary json" 2>/dev/null |
    python3 -I -c 'import json,sys
d=json.load(sys.stdin)
# FRR puts "peers" at the top level for l2vpn evpn; other address families nest it one level down
for fam in [d]+[v for v in d.values() if isinstance(v,dict)]:
    p=fam.get("peers",{}).get(sys.argv[1])
    if p: print(p.get("state","")); break' "$EVPN_PEER" 2>/dev/null || true)
  [[ "$state" == Established ]] && est=$((est + 1)) || echo "      $pod: $EVPN_PEER ${state:-not in the l2vpn evpn summary}"
  has=$(mk -n openshift-frr-k8s exec "$pod" -c frr -- vtysh -c "show evpn vni json" 2>/dev/null |
    python3 -I -c 'import json,sys
d=json.load(sys.stdin)
print("yes" if any(str(v.get("vni"))==sys.argv[1] for v in d.values()) else "no")' "$VNI" 2>/dev/null || true)
  [[ "$has" == yes ]] && vni=$((vni + 1)) || echo "      $pod: VNI $VNI not known to FRR"
done
(( pods > 0 && est == pods )) && ok "FRR on $est/$pods nodes: $EVPN_PEER Established (l2vpn evpn)" || bad "FRR on nodes: $EVPN_PEER Established (l2vpn evpn)" "$est/$pods"
(( pods > 0 && vni == pods )) && ok "FRR on $vni/$pods nodes knows VNI $VNI" || bad "FRR on nodes knows VNI $VNI" "$vni/$pods"

echo "== 3 the CRS"
crs_est=$(crs '/routing/bgp/session/print terse where name~"udn-evpn"' 2>/dev/null | grep -c ' E name=udn-evpn' || true)
[[ "$crs_est" == 3 ]] && ok "CRS: 3 udn-evpn sessions Established" || bad "CRS: 3 udn-evpn sessions Established" "$crs_est"
vteps=$(crs '/interface/vxlan/vteps/print terse' 2>/dev/null | grep -cE '10\.99\.0\.[123]([^0-9]|$)' || true)
(( vteps >= 3 )) && ok "CRS knows $vteps remote VTEP entries for 10.99.0.1-3" || bad "CRS knows the three remote VTEPs" "$vteps"
imet=$(crs '/routing/route/print terse where dst-address~"imet"' 2>/dev/null | grep -c . || true)
(( imet >= 3 )) && ok "CRS has $imet IMET (Type-3) routes" || bad "CRS has IMET routes from the three nodes" "$imet"

echo "== 4 data plane from the CRS ($SEG_IF, $SEG_IP)"
# pod name, IP on the EVPN network and node, one line each. The primary UDN is the ovn-udn* interface in the
# network-status annotation (status.podIP is the default-network address).
mapfile -t pods_info < <(mk -n "$NS" get pods -l app=web -o json 2>/dev/null | python3 -I -c 'import json,sys
for p in json.load(sys.stdin)["items"]:
    ann=p["metadata"].get("annotations",{}).get("k8s.v1.cni.cncf.io/network-status","[]")
    ip=next((n["ips"][0] for n in json.loads(ann) if str(n.get("interface","")).startswith("ovn-udn")),"")
    print(p["metadata"]["name"], ip or "-", p["spec"].get("nodeName","-"))' 2>/dev/null || true)
(( ${#pods_info[@]} > 0 )) || bad "web pods exist in $NS"
declare -a ips=() names=() nodes=()
for line in "${pods_info[@]}"; do
  read -r n ip node <<<"$line"
  if [[ "$ip" == - ]]; then bad "$n has an IP on the EVPN network" "no ovn-udn interface in the network-status annotation"; continue; fi
  names+=("$n"); ips+=("$ip"); nodes+=("$node")
  ok "$n ($node): $ip on the EVPN network"
  out=$(crs "/ping address=$ip interface=$SEG_IF count=3" 2>&1 || true)
  rcv=$(grep -o 'received=[0-9]*' <<<"$out" | tail -n 1 | cut -d= -f2 || true)
  [[ "${rcv:-0}" -ge 1 ]] && ok "CRS ping $ip across the VXLAN: $rcv/3 replies" || bad "CRS ping $ip across the VXLAN" "$(tail -n 2 <<<"$out" | tr '\n' ' ')"
  mac=$(crs "/ip/arp/print terse where address=$ip" 2>/dev/null | grep -o 'mac-address=[0-9A-F:]*' | head -n 1 || true)
  [[ -n "$mac" ]] && ok "CRS ARP on $SEG_IF: $ip $mac" || bad "CRS has an ARP entry for $ip on $SEG_IF"
done

echo "== 5 pod to pod across nodes"
if (( ${#ips[@]} < 2 )); then
  skip "need two web pods with an EVPN IP"
elif [[ "${nodes[0]}" == "${nodes[1]}" ]]; then
  skip "both pods run on ${nodes[0]}: no node-to-node VXLAN to test" "the anti-affinity is only a preference"
else
  if ! mk -n "$NS" exec "${names[0]}" -- true >/dev/null 2>&1; then
    bad "exec into ${names[0]}" "kubectl exec failed, cross-node not tested"
  elif mk -n "$NS" exec "${names[0]}" -- wget -q -T 4 -O /dev/null "http://${ips[1]}:$WEB_PORT/" >/dev/null 2>&1; then
    ok "${names[0]} (${nodes[0]}) -> ${ips[1]} (${nodes[1]}) over VXLAN"
  else
    bad "${names[0]} (${nodes[0]}) -> ${ips[1]} (${nodes[1]})" "check the AS path: the CRS must strip 65531 (output.remove-private-as), and nexthop-choice=propagate"
  fi
fi

echo "== $pass passed, $failed failed, $skipped skipped"
(( failed == 0 ))
