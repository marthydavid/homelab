# Gateway API on metal1

Two Gateway API implementations on metal1, both on Gateway API **v1.7.0 (experimental channel)**:

| GatewayClass | Implementation | Version | App |
|----|----|----|----|
| `traefik` | Traefik Proxy | v3.8.1 (chart 43.1.0) | `gateway-api-traefik-metal1` |
| `haproxy` | HAProxy Unified Gateway | 1.1.3 (chart 1.4.2) | `gateway-api-haproxy-unified-gateway-metal1` |

CRDs: `gateway-api-crds-metal1`. The ingress operator switch (`managementMode: Unmanaged`) is its own app,
`okd-ingress-operator-metal1` (`argocd/apps/okd/ingress-operator`): ArgoCD dry-runs all of an app's resources before
any sync wave, and the operator's admission policy rejects the CRD dry-runs until the switch is applied. Demo:
`gateway-api-demo-colors-metal1`.

## Cluster state

metal1 was upgraded for this on 2026-12-08: 4.22.0-okd-scos.10 -> 5.0.0-okd-scos.9 (graph edge, channel
`stable-scos-5`) -> **5.1.0-okd-scos.ec.7** (engineering candidate, explicit `--to-image`, no graph edge; it may
have no update path to 5.1 GA). The unused local-storage-operator was removed first (#2113): its v4.21 CSV capped
the cluster at 4.22. Release images come from registry.ci.openshift.org through the Nexus proxy
`registry-ci-openshift-org` (#2118). etcd backups from before each step are on sm1 in `/home/core/backup-pre-okd5-*`
and `/home/core/backup-pre-okd51-*`.

## Why OKD 5.1 and `managementMode: Unmanaged`

On OKD the cluster ingress operator owns the Gateway API CRDs (4.22: v1.4.1 standard, 5.0: v1.5.1, 5.1: v1.6.3) and a
ValidatingAdmissionPolicy (`openshift-ingress-operator-gatewayapi-crd-admission`) rejects any other change to them, even
creating a missing CRD. Neither implementation runs on those:

- Traefik v3.8 builds TLSRoute, ListenerSet and TCPRoute v1 informers unconditionally and waits for them to sync.
- HUG 1.1.x supports only Gateway API v1.7.0 and watches TLSRoute **v1alpha2**, which only the experimental channel
  serves (HUG 1.0.x does the same).

`Ingress.operator.openshift.io/cluster` `spec.gatewayAPI.managementMode: Unmanaged` hands the CRDs to the admin: the
operator deletes its admission policy, stops ensuring CRDs and stops the OpenShift (Istio) Gateway implementation. The
`GatewayAPIManagementMode` feature gate is on by default (and in OKD) only from 5.1; in 5.0 it is TechPreviewNoUpgrade.
With the gate on, unmanaged CRDs raise the `GatewayAPIUnmanagedCRDsFound` alert instead of degrading the ingress
ClusterOperator.

## Addresses

MetalLB pool `gateways` (192.168.22.0/24, `autoAssign: false`, BGP /32s to the CRS354, app
`okd-metallb-operator-metal1`). One Service, hence one IP, per Gateway:

| Gateway (`color-gateways/`) | Class | IP | Colors |
|----|----|----|----|
| `blue-yellow` | haproxy | 192.168.22.10 | blue, yellow |
| `green` | haproxy | 192.168.22.11 | green |
| `red-gray` | traefik | 192.168.22.20 | red, gray |
| `brown` | traefik | 192.168.22.21 | brown |

- Traefik: one instance, one entrypoint per Gateway (listener port = entrypoint port: 8000, 8001), one LoadBalancer
  Service per entrypoint. Traefik writes the main Service's address (192.168.22.20) into every Gateway's status.
- HUG: one release per Gateway (`--gateway-ns-name`, `--hug-service-label`), as HUG adds all listeners of the Gateways
  it serves to a single Service. Chart hook Jobs are off; HUG CRDs come from the `v1.1.3` source tag.
- Routes attach by namespace label `gateway.marthy.xyz/gateway=<gateway>`; hosts are `<color>.gw.metal1.okd.marthy.xyz`.

```bash
curl -H 'Host: yellow.gw.metal1.okd.marthy.xyz' http://192.168.22.10/
```

## Upgrading

Gateway API CRDs, Traefik and HUG move together: HUG releases pin exactly one Gateway API version. The CRD URL in
`argocd/apps/gateway-api/crds/kustomization.yaml` and the HUG CRD tag in
`argocd/apps/gateway-api/haproxy-unified-gateway/kustomization.yaml` are not tracked by Renovate.

The `Unmanaged` switch lives in `argocd/apps/okd/ingress-operator` (app `okd-ingress-operator-metal1`), separate from the CRDs app, so it can sync before ArgoCD dry-runs the v1.7.0 CRDs against the ingress operator's admission policy.

## DNS

ExternalDNS `gateways` (OLM operator, `argocd/apps/okd/external-dns-operator`) publishes the colour hostnames to Route53 (zone marthy.xyz). Only gw.metal1.okd.marthy.xyz names are written, because only the labelled gateway Services are read; the domain filter itself is `marthy.xyz`, since this operand ignores a hosted zone that is a parent of the filter. The operator cannot read HTTPRoutes, so it reads the gateway LoadBalancer Services labelled `external-dns.marthy.xyz/publish=true`; their `external-dns.alpha.kubernetes.io/hostname` annotation lists the hostnames by hand. When an HTTPRoute hostname changes, update that annotation in the Traefik or HUG values too.

cert-manager's DNS-01 propagation check asks only the cluster DNS service (`--dns01-recursive-nameservers-only`, `172.30.0.10:53`, set in the CertManager operand): the Route53 authoritative nameservers are not reachable from the restricted metal1 network.

## Envoy Gateway

Third implementation, `argocd/apps/gateway-api/envoy-gateway` (chart `oci://docker.io/envoyproxy/gateway-helm` v1.10.1, GatewayClass `envoy`). The chart bundles Gateway API v1.6.1 CRDs and the upstream safe-upgrades ValidatingAdmissionPolicy; both are removed (kustomize `$patch: delete`, `crds.gatewayAPI.safeUpgradePolicy.enabled: false`) so the v1.7.0 experimental CRDs from `crds/` stay in charge. Only the `gateway.envoyproxy.io` CRDs are installed. Envoy Gateway is built against Gateway API 1.6, so the 1.7 fields it does not know about are ignored.

Envoy Gateway creates one Envoy Deployment and LoadBalancer Service per Gateway in `envoy-gateway-system`. Their UID 65532 needs the `nonroot-v2` SCC (RoleBinding for all service accounts in the namespace). Per-Gateway Service settings (MetalLB IP, ExternalDNS label and hostnames) are set in the `EnvoyProxy` objects next to the Gateways (`infrastructure.parametersRef`).

| Gateway | IP | Colours |
|---|---|---|
| purple-orange | 192.168.22.30 | purple, orange |
| pink | 192.168.22.31 | pink |

## Client certificate authentication (mTLS)

Every Gateway's `https` listener requires a client certificate (Gateway API `spec.tls.frontend.default.validation`, mode `AllowValidOnly`). The CA is a cert-manager self-signed root, `cert-manager/gateway-client-ca` (10 years), exposed as ClusterIssuer `gateway-client-ca` (`argocd/apps/okd/cert-manager-operator/gateway-client-ca.yaml`). trust-manager (`TrustManager/cluster` from the cert-manager operator) copies only its public `ca.crt` into ConfigMap `color-gateways/gateway-client-ca`, which the Gateways reference. Plain `http` still only redirects.

All keys created here (Let's Encrypt wildcard, client CA, client certificates) are ECDSA P-384.

A demo client certificate is issued as `color-gateways/gw-client-demo` (`demo-colors/client-certificates.yaml`):

```bash
kubectl -n color-gateways get secret gw-client-demo -o jsonpath='{.data.tls\.crt}' | base64 -d > client.crt
kubectl -n color-gateways get secret gw-client-demo -o jsonpath='{.data.tls\.key}' | base64 -d > client.key
curl --cert client.crt --key client.key https://blue.gw.metal1.okd.marthy.xyz/
```

Support per implementation: Traefik v3.8 and Envoy Gateway v1.10 implement `spec.tls.frontend` (ConfigMap with `ca.crt`). HAProxy Unified Gateway v1.1.3 has no documented support; check with a request without a client certificate after changes.
