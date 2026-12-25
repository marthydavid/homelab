#!/usr/bin/env bash
# Shared settings and helpers for demo/udn-evpn. Everything is overridable from the environment.
set -euo pipefail

HUB_CTX=${HUB_CTX:-sm4}              # ArgoCD hub (nas)
CLUSTER_CTX=${CLUSTER_CTX:-metal1}   # target cluster
APP=${APP:-demo-udn-evpn-metal1}
BRANCH=${BRANCH:-feat/udn-evpn-demo} # branch the hub Application reads

NS=demoevpn
CUDN=demoevpn
RA=udn-evpn-demo
VTEP=udn-evpn-demo
SEL=homelab/udn-evpn-demo=true       # label on everything this demo creates
EVPN_PEER=192.168.11.2               # second address of the CRS on VLAN 11: BGP peer and VTEP
VNI=10100
SEG_IF=vlan3000                      # CRS interface on the pods' Layer 2 segment
SEG_IP=10.200.0.254
WEB_PORT=8080

CRS_USER=${CRS_USER:-admin}
CRS_ADDR=${CRS_ADDR:-192.168.10.1}
CRS_KEY=${CRS_KEY-$HOME/.ssh/id_rsa}  # CRS_KEY= (empty) falls back to the ssh default / agent

hub() { kubectl --context "$HUB_CTX" "$@"; }
mk() { kubectl --context "$CLUSTER_CTX" "$@"; }

_crs_ssh_opts() {
  CRS_OPTS=(-o BatchMode=yes -o ConnectTimeout=5)
  if [[ -n "$CRS_KEY" && -r "$CRS_KEY" ]]; then CRS_OPTS+=(-i "$CRS_KEY" -o IdentitiesOnly=yes); fi
}
# RouterOS command over key-based ssh. "+ct512w": no colours, no terminal detection, 512 columns,
# so terse tables are not clipped. RouterOS ends lines with \r\n (an empty print is just "\r\n"), so strip
# the \r: otherwise [[ -z "$(crs ...)" ]] is never true. pipefail keeps ssh's exit status.
# NOTE: ssh reads stdin. Never call crs() inside a 'while read' loop, iterate over an array (mapfile).
crs() { _crs_ssh_opts; ssh "${CRS_OPTS[@]}" "${CRS_USER}+ct512w@${CRS_ADDR}" "$@" | tr -d '\r'; }
crs_scp() { _crs_ssh_opts; scp -q "${CRS_OPTS[@]}" "$@"; }

die() { echo "error: $*" >&2; exit 1; }

# status condition of a cluster-scoped object on the cluster: cond <resource> <name> <type>
cond() { mk get "$1" "$2" -o jsonpath="{.status.conditions[?(@.type==\"$3\")].status}" 2>/dev/null; }
cond_true() { [[ "$(cond "$@")" == True ]]; }
