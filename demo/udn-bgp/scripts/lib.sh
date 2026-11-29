#!/usr/bin/env bash
# Shared settings and helpers for demo/udn-bgp. Everything is overridable from the environment.
set -euo pipefail

HUB_CTX=${HUB_CTX:-sm4}              # ArgoCD hub (nas)
CLUSTER_CTX=${CLUSTER_CTX:-metal1}   # target cluster
APP=${APP:-demo-udn-bgp-metal1}
BRANCH=${BRANCH:-feat/udn-bgp-demo}  # branch the hub Application reads

DEMO_NS=demoudn
CTRL_NS=demoudn-control
CUDN=demoudn
RA=udn-bgp-demo
PEER_IP=192.168.11.1                 # CRS354 on VLAN 11
UDN_CIDR=10.100.0.0/16
SMALL_CIDR=10.101.0.0/16             # parent range of the three /28 networks (manifests/subnets28.yaml)
SMALL_SEL=homelab/udn-bgp-demo-subnet=28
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
crs() { _crs_ssh_opts; ssh "${CRS_OPTS[@]}" "${CRS_USER}+ct512w@${CRS_ADDR}" "$@" | tr -d '\r'; }
crs_scp() { _crs_ssh_opts; scp -q "${CRS_OPTS[@]}" "$@"; }

die() { echo "error: $*" >&2; exit 1; }
