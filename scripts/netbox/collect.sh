#!/usr/bin/env bash
# Dump network facts for scripts/netbox/sync.py into <dir>.
# Re-running into the same <dir> keeps the last good dump of anything that is unreachable.
# Token: kubectl --context sm4 -n netbox get secret netbox-sync-token -o jsonpath='{.data.token}' | base64 -d
# Needs: SSH keys for admin@CRS354 (192.168.10.1) and GDL-Main (192.168.0.1), kube contexts metal1 and sm4.
set -euo pipefail
D=${1:?usage: collect.sh <dir>}
mkdir -p "$D"

ros='/ip address print terse; /ip pool print terse; /ip dhcp-server network print terse;
/ip dhcp-server lease print terse; /ip arp print terse where !invalid; /ip dns static print terse'
ssh -o ConnectTimeout=5 admin+ct512w@192.168.10.1 "$ros" > "$D/crs.txt.tmp" && mv "$D/crs.txt.tmp" "$D/crs.txt"
ssh -o ConnectTimeout=5 admin+ct512w@192.168.0.1 "$ros" > "$D/gdl.txt.tmp" && mv "$D/gdl.txt.tmp" "$D/gdl.txt"

# A cluster that is down (metal1 is often powered off) is skipped; sync.py then leaves its objects alone.
for c in metal1 sm4; do
  if ! kubectl --context "$c" get --raw /readyz --request-timeout=5s >/dev/null 2>&1; then
    echo "WARN: $c unreachable, skipped" >&2; continue
  fi
  kubectl --context "$c" get svc -A -o json \
    | jq '[.items[] | select(.spec.type=="LoadBalancer") | {ns:.metadata.namespace,name:.metadata.name,ips:[.status.loadBalancer.ingress[]?.ip]}]' \
    > "$D/$c-lbsvc.json.tmp" && mv "$D/$c-lbsvc.json.tmp" "$D/$c-lbsvc.json"
  if [ "$c" = metal1 ]; then
    kubectl --context metal1 get clusteruserdefinednetworks,userdefinednetworks -A -o json \
      | jq '[.items[] | {kind, name:.metadata.name, ns:.metadata.namespace, spec:.spec}]' > "$D/metal1-udn.json.tmp" && mv "$D/metal1-udn.json.tmp" "$D/metal1-udn.json"
  fi
done
echo "collected into $D"
