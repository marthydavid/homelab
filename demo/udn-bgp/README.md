# demo/udn-bgp: a user-defined network advertised over BGP (no EVPN)

A test that one namespace on metal1 (OKD 4.22) can sit on its own OVN-Kubernetes network, that this
network's subnet is advertised over plain BGP to the CRS354, and that a host on VLAN 10 can reach a
pod on it. The recipe follows Red Hat's
[Exposing OpenShift networks using BGP](https://developers.redhat.com/articles/2025/10/23/exposing-openshift-networks-using-bgp);
EVPN is not used anywhere.

```
workstation 192.168.10.54 ──VLAN 10── CRS354 (AS 64501) ──VLAN 11 192.168.11.1── sm1/sm2/sm3 (AS 65531)
   curl http://10.100.x.x:8080                  ▲ learns 10.100.0.0/16            frr-k8s ── ClusterUserDefinedNetwork demoudn
                                                │ advertises 192.168.10.0/24                (Layer 2, 10.100.0.0/16)
                                                └── eBGP, no multihop, no BFD                  └ pod nginx in namespace demoudn
```

## What it creates

| Where | What |
|---|---|
| metal1, namespace `demoudn` | label `k8s.ovn.org/primary-user-defined-network` (set at creation), nginx-unprivileged on 8080 |
| metal1, cluster | `ClusterUserDefinedNetwork/demoudn` (Layer 2, `Persistent` IPAM, 10.100.0.0/16, selects only `demoudn`) |
| metal1, `openshift-frr-k8s` | `FRRConfiguration/udn-bgp-demo-crs`: neighbor 192.168.11.1 AS 64501, receives only 192.168.10.0/24 |
| metal1, cluster | `RouteAdvertisements/udn-bgp-demo`: `PodNetwork`, default VRF, all nodes |
| metal1, `demoudn-control` | busybox on the default network, only to prove isolation |
| metal1, `demoudn28-a/b/c` | three more namespaces, each with its own Layer 2 `ClusterUserDefinedNetwork` on a /28 (10.101.0.0/28, .16/28, .32/28) and an nginx pod (`manifests/subnets28.yaml`). They carry the same label, so `RouteAdvertisements/udn-bgp-demo` advertises each /28 as its own route |
| metal1, `demoudn2` | a fourth one-namespace network on 10.101.0.48/28 with an nginx pod (`manifests/demoudn2.yaml`), same labels as the three above |
| CRS354 | three eBGP connections (one per node), two route-filter chains, all tagged `comment=udn-bgp-demo` |

It uses a `ClusterUserDefinedNetwork` rather than a namespaced `UserDefinedNetwork` because
RouteAdvertisements only selects the default network and ClusterUserDefinedNetworks (and the namespaced
CRD has no EVPN fields either). The CRD does list a `PrimaryUserDefinedNetworks` selector, but its validation
rejects it ("Only DefaultNetwork or ClusterUserDefinedNetworks can be selected", checked with a server-side dry-run
on 4.22), so a pod on a namespaced UDN cannot be reached from VLAN 10. Scoped by `namespaceSelector` to a single namespace it behaves like one
UDN for one namespace.

## Order

1. **Cluster setting (once).** `argocd/apps/okd/ovn-kubernetes-config` (its own PR to `main`) sets
   `Network/cluster` `routeAdvertisements: Enabled`. metal1 auto-syncs, so merging it rolls ovnkube on
   all three nodes. It stays enabled afterwards; `down.sh` never reverts it.
2. **CRS.** `scripts/crs.sh show` prints the RouterOS commands, `scripts/crs.sh apply` takes a config
   export (`~/.cache/udn-bgp-demo/`), imports `crs/apply.rsc` and prints the result. The change is additive
   and tagged, so `scripts/crs.sh remove` takes out exactly what was added. A CRS that was applied before
   the /28 networks existed only accepts 10.100.0.0/16: `scripts/crs.sh widen` adds the one rule for
   10.101.0.0/16 (same backup, same tag). Until then the /28s exist and are advertised, but the CRS drops them.
3. **Deploy.** `scripts/up.sh` checks the prerequisites, creates a temporary Application on the hub
   (`hub/application.yaml`, reads this branch, not `main`) and waits for Synced/Healthy.
4. **Test.** `scripts/test.sh` from the workstation.
5. **Tear down.** `scripts/down.sh` deletes the Application (cascade) and verifies nothing is left;
   `scripts/crs.sh remove` takes the peering off the CRS.

Hub context `sm4`, cluster context `metal1`, CRS `admin@192.168.10.1` with `~/.ssh/id_rsa`; override
with `HUB_CTX`, `CLUSTER_CTX`, `CRS_USER`, `CRS_ADDR`, `CRS_KEY`.

## What test.sh asserts

1. `ClusterUserDefinedNetwork` is `NetworkCreated`, `RouteAdvertisements` is `Accepted`.
2. frr-k8s on every node has 192.168.11.1 `Established`, and the CRS shows three `udn-bgp` sessions up.
3. The CRS has a route for 10.100.0.0/16 and advertises it to nobody (checked in `/routing/bgp/advertisements`,
   so it cannot leak to GDL-Main).
4. `curl http://<pod IP>:8080/` from this host returns the page. The reply leaves through the node because
   the CRS hands the nodes 192.168.10.0/24.
5. A pod on the default network cannot reach that IP.
6. For each of the three /28 networks: it is created, the CRS has its /28, the pod's address is inside the
   /28, `curl` returns 200, and a default-network pod cannot reach it.

## Notes

- **Routing policy on the CRS.** In from the nodes: only 10.100.0.0/16 and 10.101.0.0/16 (max 64 routes), tagged with the
  well-known community `no-advertise`. Out to the nodes: only the connected 192.168.10.0/24. Nothing goes
  onwards: GDL-Main is protected by its `output` chain, but the nas MetalLB peer (`bgp1`, AS 65530) has no
  output filter and received the prefix on the first live run, hence the community. `test.sh` checks that
  no peer is sent 10.100.0.0/16.
- **CPU.** The CRS354 is a single 650 MHz MIPS core and routes this traffic in software unless a flow is
  fasttracked (its forward chain has an L3HW fasttrack rule for established flows). Keep tests to
  `curl`/`ping`, no throughput tests.
- **Firewall.** The CRS forward chain has no drop rule, so VLAN 10 to the nodes needs no change.
- **Images.** metal1 has no direct internet: `docker.io` images come through the Nexus mirror.
- **Immutability.** A CUDN spec cannot be edited; delete and re-create. A namespace cannot be given the
  primary-UDN label after creation.
- **ASNs.** Cluster 65531, CRS 64501, nas 65530 (MetalLB on the hub cluster).

## Stage 2: a VM on the same network (not built)

Install OKD Virtualization (new `argocd/apps/okd/kubevirt-hyperconverged/`: namespace, OperatorGroup,
Subscription `community-kubevirt-hyperconverged` from `community-operators`, channel `stable`, then a
`HyperConverged` CR), and add a `VirtualMachine` with a `containerDisk` to `demoudn` using the `l2bridge`
binding. The storage class here is RWO only, so no live migration. On a primary UDN, `virtctl ssh`,
`oc port-forward` and headless services do not work for VMs; reach the VM by its IP from VLAN 10.
