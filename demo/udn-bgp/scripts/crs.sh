#!/usr/bin/env bash
# CRS354 side of the demo. Usage: crs.sh show | status | backup | apply | remove
#   show    print the RouterOS commands apply would run (changes nothing)
#   status  read-only: the demo's BGP sessions, routes and anything advertised from 10.100.0.0/16
#   backup  /export the running config and copy it to ~/.cache/udn-bgp-demo/ (sensitive values hidden)
#   apply   backup, upload crs/apply.rsc, import it; refuses if already applied
#   remove  upload crs/remove.rsc and import it (deletes exactly what apply added)
source "$(dirname "$0")/lib.sh"
here=$(cd "$(dirname "$0")/.." && pwd)

tagged() { crs '/routing/bgp/connection/print terse where comment=udn-bgp-demo'; }

backup() {
  local dir="${XDG_CACHE_HOME:-$HOME/.cache}/udn-bgp-demo" stamp
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  mkdir -p "$dir"
  crs "/export file=udn-bgp-pre-$stamp" >/dev/null
  crs_scp "${CRS_USER}@${CRS_ADDR}:udn-bgp-pre-$stamp.rsc" "$dir/"
  crs "/file remove [find name=\"udn-bgp-pre-$stamp.rsc\"]"
  echo "config backup: $dir/udn-bgp-pre-$stamp.rsc"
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
  echo "== sessions"; crs '/routing/bgp/session/print terse where name~"udn-bgp"'
  echo "== routes in $UDN_CIDR"; crs "/ip/route/print terse where dst-address in $UDN_CIDR"
  echo "== advertisements of $UDN_CIDR to any peer (must stay empty)"
  crs '/routing/bgp/advertisements/print terse' | grep 'dst=10\.100\.' || echo "(none)"
  ;;
backup) backup ;;
apply)
  [[ -z "$(tagged)" ]] || die "already applied (connections tagged udn-bgp-demo exist); run 'remove' first"
  backup
  run_rsc "$here/crs/apply.rsc" udn-bgp-apply.rsc
  tagged
  ;;
remove)
  run_rsc "$here/crs/remove.rsc" udn-bgp-remove.rsc
  echo "remaining tagged connections:"; tagged || true
  ;;
*) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
