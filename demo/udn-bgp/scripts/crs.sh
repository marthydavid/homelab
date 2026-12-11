#!/usr/bin/env bash
# CRS354 side of the demo. Usage: crs.sh show | status | backup | apply | widen | remove
#   show    print the RouterOS commands apply would run (changes nothing)
#   status  read-only: the demo's BGP sessions, routes and anything advertised from 10.100.0.0/16 or 10.101.0.0/16
#   backup  /export the running config and copy it to ~/.cache/udn-bgp-demo/ (sensitive values hidden)
#   apply   backup, upload crs/apply.rsc, import it; refuses if already applied
#   widen   for a CRS applied before the /28 networks existed: also accept 10.101.0.0/16 (crs/widen.rsc)
#   remove  upload crs/remove.rsc and import it (deletes exactly what apply and widen added)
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
  echo "== routes in $SMALL_CIDR"; crs "/ip/route/print terse where dst-address in $SMALL_CIDR"
  echo "== advertisements of $UDN_CIDR / $SMALL_CIDR to any peer (must stay empty)"
  crs '/routing/bgp/advertisements/print terse' | grep -E 'dst=10\.10[01]\.' || echo "(none)"
  ;;
backup) backup ;;
apply)
  [[ -z "$(tagged)" ]] || die "already applied (connections tagged udn-bgp-demo exist); run 'remove' first"
  backup
  run_rsc "$here/crs/apply.rsc" udn-bgp-apply.rsc
  tagged
  ;;
widen)
  [[ -n "$(tagged)" ]] || die "not applied yet; 'apply' already accepts $SMALL_CIDR"
  # grep -c, not -q: -q exits early and pipefail reports the SIGPIPE as a failure
  n=$(crs '/routing/filter/rule/print terse where chain=udn-bgp-in' | grep -c '10\.101\.0\.0/16' || true)
  (( n == 0 )) || die "already widened ($SMALL_CIDR is in chain udn-bgp-in)"
  backup
  run_rsc "$here/crs/widen.rsc" udn-bgp-widen.rsc
  rules=$(crs '/routing/filter/rule/print terse where chain=udn-bgp-in')
  echo "$rules"
  # the new accept must be in, and the closing reject must still be the last rule of the chain
  [[ "$(grep -c '10\.101\.0\.0/16' <<<"$rules" || true)" == 1 && "$(tail -n 1 <<<"$rules")" == *"rule=reject"* ]] ||
    die "chain udn-bgp-in does not look right after the import, see the rules above"
  ;;
remove)
  run_rsc "$here/crs/remove.rsc" udn-bgp-remove.rsc
  echo "remaining tagged connections:"; tagged || true
  ;;
*) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
