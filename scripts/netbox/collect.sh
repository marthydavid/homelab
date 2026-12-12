#!/usr/bin/env bash
# Dump network facts for scripts/netbox/sync.py into <dir>.
# Needs: SSH keys for admin@CRS354 (192.168.10.1) and GDL-Main (192.168.0.1), kube contexts metal1 and sm4.
set -euo pipefail
D=${1:?usage: collect.sh <dir>}
mkdir -p "$D"

ros='/ip address print terse; /ip pool print terse; /ip dhcp-server network print terse;
/ip dhcp-server lease print terse; /ip arp print terse where !invalid; /ip dns static print terse'
ssh -o ConnectTimeout=5 admin+ct512w@192.168.10.1 "$ros" > "$D/crs.txt"
ssh -o ConnectTimeout=5 admin+ct512w@192.168.0.1 "$ros" > "$D/gdl.txt"

for c in metal1 sm4; do
  kubectl --context "$c" get svc -A -o json \
    | jq '[.items[] | select(.spec.type=="LoadBalancer") | {ns:.metadata.namespace,name:.metadata.name,ips:[.status.loadBalancer.ingress[]?.ip]}]' \
    > "$D/$c-lbsvc.json"
done
kubectl --context metal1 get clusteruserdefinednetworks,userdefinednetworks -A -o json \
  | jq '[.items[] | {kind, name:.metadata.name, ns:.metadata.namespace, spec:.spec}]' > "$D/metal1-udn.json"
echo "collected into $D"
