#!/usr/bin/env bash
# CRS354 side of the EVPN experiment. Usage: crs.sh show | status | backup | apply | remove
#   show    print the RouterOS commands apply would run (changes nothing)
#   status  read-only: the EVPN sessions, VXLAN interface, remote VTEPs, EVPN routes and ARP on the segment
#   backup  /export the running config and copy it to ~/.cache/udn-evpn-demo/ (sensitive values hidden)
#   apply   refuses if anything it would add already exists, backs up, imports crs/apply.rsc, verifies it
#   remove  upload crs/remove.rsc and import it (deletes exactly what apply added, safe to repeat)
source "$(dirname "$0")/lib.sh"
here=$(cd "$(dirname "$0")/.." && pwd)

tagged() { crs '/routing/bgp/connection/print terse where comment=udn-evpn-demo'; }
count() { local n; n=$(grep -c . <<<"$1" || true); echo "$n"; }

backup() {
  local dir="${XDG_CACHE_HOME:-$HOME/.cache}/udn-evpn-demo" stamp
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  mkdir -p "$dir"
  crs "/export file=udn-evpn-pre-$stamp" >/dev/null
  crs_scp "${CRS_USER}@${CRS_ADDR}:udn-evpn-pre-$stamp.rsc" "$dir/"
  crs "/file remove [find name=\"udn-evpn-pre-$stamp.rsc\"]"
  echo "config backup: $dir/udn-evpn-pre-$stamp.rsc"
}

run_rsc() { # run_rsc <local file> <remote name>
  crs_scp "$1" "${CRS_USER}@${CRS_ADDR}:$2"
  crs "/import file-name=$2"
  crs "/file remove [find name=\"$2\"]"
}

case "${1:-}" in
show) cat "$here/crs/apply.rsc" ;;
status)
  echo "== connections"; tagged
  echo "== sessions"; crs '/routing/bgp/session/print terse where name~"udn-evpn"'
  echo "== vxlan"; crs "/interface/vxlan/print terse where comment=udn-evpn-demo"
  echo "== remote VTEPs"; crs '/interface/vxlan/vteps/print terse'
  echo "== EVPN instance"; crs '/routing/bgp/evpn/print terse where comment=udn-evpn-demo'
  echo "== EVPN routes: IMET (one per VTEP)"; crs '/routing/route/print terse where dst-address~"imet"'
  echo "== EVPN routes: MAC/IP (pods)"; crs '/routing/route/print terse where dst-address~"macip"'
  echo "== vxlan fdb"; crs '/interface/vxlan/fdb/print terse'
  echo "== arp on $SEG_IF"; crs "/ip/arp/print terse where interface=$SEG_IF"
  ;;
backup) backup ;;
apply)
  [[ -z "$(tagged)" ]] || die "already applied (connections tagged udn-evpn-demo exist); run 'remove' first"
  # refuse to touch anything that is not ours: each of these must be absent before the import
  clash=""
  for q in "/interface/vxlan/print terse where vni=$VNI" \
           "/interface/bridge/vlan/print terse where vlan-ids=3000" \
           "/ip/address/print terse where address=$EVPN_PEER/32" \
           "/ip/address/print terse where address=$SEG_IP/24" \
           "/ip/route/print terse where dst-address in 10.99.0.0/24" \
           "/routing/bgp/connection/print terse where name~\"udn-evpn\""; do
    out=$(crs "$q")
    [[ -z "$out" ]] || clash+=$'\n'"  $q"$'\n'"    $out"
  done
  [[ -z "$clash" ]] || die "something apply.rsc would add already exists, not touching it:$clash"
  backup
  run_rsc "$here/crs/apply.rsc" udn-evpn-apply.rsc
  # the import stops at the first error and leaves what ran before it, so check that all of it is there
  n_conn=$(count "$(tagged)")
  n_vx=$(count "$(crs '/interface/vxlan/print terse where comment=udn-evpn-demo')")
  n_evpn=$(count "$(crs '/routing/bgp/evpn/print terse where comment=udn-evpn-demo')")
  n_addr=$(count "$(crs '/ip/address/print terse where comment=udn-evpn-demo')")
  n_rt=$(count "$(crs '/ip/route/print terse where comment=udn-evpn-demo')")
  n_vlan=$(count "$(crs '/interface/vlan/print terse where comment=udn-evpn-demo')")
  n_bv=$(count "$(crs '/interface/bridge/vlan/print terse where comment=udn-evpn-demo')")
  echo "connections=$n_conn/3 vxlan=$n_vx/1 evpn=$n_evpn/1 addresses=$n_addr/2 routes=$n_rt/3 vlan=$n_vlan/1 bridge-vlan=$n_bv/1"
  [[ "$n_conn$n_vx$n_evpn$n_addr$n_rt$n_vlan$n_bv" == 3112311 ]] ||
    die "apply.rsc did not complete. Run 'crs.sh remove' (safe to repeat), read the error above, fix crs/apply.rsc"
  echo "applied. Sessions come up once the cluster side exists: scripts/up.sh, then scripts/test.sh"
  ;;
remove)
  run_rsc "$here/crs/remove.rsc" udn-evpn-remove.rsc
  echo "remaining tagged objects (all must be empty):"
  tagged; crs '/interface/vxlan/print terse where comment=udn-evpn-demo'; crs '/ip/address/print terse where comment=udn-evpn-demo'
  ;;
*) sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
