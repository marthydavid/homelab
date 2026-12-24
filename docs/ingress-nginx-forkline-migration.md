# Migrating ingress-nginx on nas to the Forkline fork

How to move the nas ingress controller from the retired upstream
[kubernetes/ingress-nginx](https://github.com/kubernetes/ingress-nginx) to
[forkline/ingress-nginx](https://github.com/forkline/ingress-nginx), with checks before, during and after,
and a rollback that works even when the controller itself is down.

Written 2026-12-24 against upstream chart `4.15.1` (controller `v1.15.1`) and Forkline `2026.12.16`.

## Why

- Upstream is retired: best-effort maintenance ended in March 2026, and the repository is archived. `v1.15.1`
  (2026-03-19) is the last release and gets no more security fixes.
- Forkline keeps the code in strict maintenance mode (no features, no behaviour changes, only dependency
  updates and security patches) and releases with date-based versions (`2026.12.16`).
- Since `v1.15.1` the fork has shipped, among others:

| Fork release | Security change |
|---|---|
| 2026.11.29 | Internal configuration authenticated over mTLS Unix sockets (GHSA-6jvq-g3rh-vrh3) |
| 2026.11.18 | NGINX 1.31.9 for critical HTTP/2 remote code execution bugs |
| 2026.11.17 | Go 1.26.11 (GO-2026-6859), OWASP CRS 4.30.0 (CVE-2026-61619), njs 1.0.2 (CVE-2026-78689), ModSecurity 3.0.17 (CVE-2026-73856) |
| 2026.11.6 | SUSE mirror configuration hardening (CVE-2026-116472) |
| 2026.12.9 | NGINX 1.31.11 |

## What runs today

| | Value |
|---|---|
| ArgoCD app | `infra-ingress-nginx-nas` (Source Hydrator, auto-sync with prune and self-heal) |
| Source | [`argocd/apps/infra/ingress-nginx/overlays/nas/kustomization.yaml`](../argocd/apps/infra/ingress-nginx/overlays/nas/kustomization.yaml), chart `ingress-nginx` `4.15.1` from `https://kubernetes.github.io/ingress-nginx` |
| Values | [`global-values.yaml`](../argocd/apps/infra/ingress-nginx/global-values.yaml), [`values-nas.yaml`](../argocd/apps/infra/ingress-nginx/values-nas.yaml) |
| Workload | DaemonSet `ingress-nginx-controller`, one pod (nas has one node, sm4, amd64) |
| Rollout | `RollingUpdate`, `maxSurge: 0`, `maxUnavailable: 1`, grace period 300 s |
| Address | Service `ingress-nginx-controller`, MetalLB `192.168.20.1`, `externalTrafficPolicy: Local` |
| IngressClass | `nginx` (default class), controller `k8s.io/ingress-nginx` |
| Admission webhook | `ingress-nginx-admission`, `failurePolicy: Fail`, certificates from the certgen hook Jobs |
| ConfigMap | `allow-snippet-annotations: "true"` |
| Ingresses | 23 objects, 33 hostnames, all class `nginx`; annotations used: `backend-protocol`, `proxy-read-timeout`, `proxy-send-timeout`, `proxy-body-size`, `whitelist-source-range`, `proxy-buffering`, `proxy-request-buffering` (no snippet annotations) |

Everything behind this controller is affected by a failed migration, including systems other clusters
depend on:

```mermaid
flowchart LR
    ing["ingress-nginx on nas<br/>192.168.20.1"]
    ing --> argocd["argocd.marthy.xyz<br/>(UI and CLI only; syncs keep working)"]
    ing --> vault["vault.marthy.xyz<br/>External Secrets on nas and metal1"]
    ing --> nexus["*.nexus.marthy.xyz<br/>image mirrors for metal1"]
    ing --> netbox["netbox.marthy.xyz"]
    ing --> apps["immich, home, headlamp, litellm,<br/>*.pecs.marthy.xyz media and monitoring"]
```

## What changes

Both charts were rendered with the nas values (`helm template` with `global-values.yaml` and
`values-nas.yaml`) and compared. Apart from chart labels, the output differs only in:

| Object | Upstream 4.15.1 | Forkline 2026.12.16 |
|---|---|---|
| DaemonSet controller image | `registry.k8s.io/ingress-nginx/controller:v1.15.1@sha256:594ceea7...` | `ghcr.io/forkline/ingress-nginx/controller:2026.12.16@sha256:7a60fb71...` |
| Certgen hook Jobs (create, patch) | `registry.k8s.io/ingress-nginx/kube-webhook-certgen:v1.6.9@sha256:01038e7d...` | `ghcr.io/forkline/ingress-nginx/kube-webhook-certgen:2026.12.16@sha256:ff5bed4b...` |
| DaemonSet volume `webhook-cert` | (no `optional`) | `optional: false` (the default, so no change) |

The chart's default values differ only in image registry, tags and digests. The published OCI chart pins
the image digests, like upstream did.

Unchanged, so no Ingress needs to be edited: IngressClass name and controller value, Service name and
address, admission webhook name, ConfigMap, leader election, RBAC, ServiceMonitor, ports, security
context (UID 101), grace period.

Inside the image the NGINX build changes: upstream `v1.15.1` used base image
`registry.k8s.io/ingress-nginx/nginx:v2.2.8`; the fork uses NGINX 1.31.11 with its patches. That is the part
that can behave differently, which is why every hostname is checked after the switch.

Both images are multi-arch (amd64, arm64) and carry attestation manifests. nas pulls from ghcr.io directly;
it is not behind the metal1 restricted network.

## Step 0 (optional, recommended): rollouts without an outage

With one node, `maxSurge: 0` and `maxUnavailable: 1` mean the old pod stops before the new one starts, so
every controller rollout, this migration included, has a gap with no ingress. Let the DaemonSet start the
new pod first. The pods use a Service, not host ports, so two can run on one node.

Add to `argocd/apps/infra/ingress-nginx/values-nas.yaml` under `controller:`:

```yaml
  updateStrategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
```

Merge it on its own, before the migration, and check that it rolled without errors:

```bash
kubectl --context sm4 -n ingress-nginx get ds ingress-nginx-controller -o jsonpath='{.spec.updateStrategy}'
```

## Step 1: baseline

Record what every hostname answers now, through the controller's address:

```bash
for h in $(kubectl --context sm4 get ingress -A -o jsonpath='{range .items[*]}{range .spec.rules[*]}{.host}{"\n"}{end}{end}' | sort -u); do printf "%-45s %s\n" "$h" "$(curl -sk -o /dev/null -m 8 -w '%{http_code}' --resolve "$h:443:192.168.20.1" "https://$h/")"; done | tee ingress-baseline.txt
```

Result on 2026-12-24 (status codes vary by app; what matters is that they do not change):

| Code | Hostnames |
|---|---|
| 200 | alert, argocd, headlamp, home, immich, litellm, nexus, ntfy, openwebui, prowlarr, qbit |
| 30x | baby, grafana, kib, netbox, overseerr, prom, radarr, seerr, sonarr, tautulli, vault |
| 400 | the 8 `*.nexus.marthy.xyz` registry hosts (no path given) |
| 401 | es, plex |
| 503 | ollama (backend down at the time) |

Also note the running version:

```bash
kubectl --context sm4 -n ingress-nginx logs ds/ingress-nginx-controller | grep -m3 -E "Release|Build|nginx version"
```

Optionally pre-pull the new images on sm4 so the new pod starts in seconds:

```bash
ssh sm4.marthy.xyz sudo k3s crictl pull ghcr.io/forkline/ingress-nginx/controller:2026.12.16@sha256:7a60fb71c03170c8df1837f7a1dad81bb586d95e4b8f31a41978cd0aed1b1ba6
```

```bash
ssh sm4.marthy.xyz sudo k3s crictl pull ghcr.io/forkline/ingress-nginx/kube-webhook-certgen:2026.12.16@sha256:ff5bed4b7efdd026a006217b33f320f3c6bd9fe5ddd448bef69a0b8a6f6b0aa7
```

## Step 2: the change

One file. In `argocd/apps/infra/ingress-nginx/overlays/nas/kustomization.yaml`:

```diff
 helmCharts:
 - name: ingress-nginx
-  repo: https://kubernetes.github.io/ingress-nginx
-  version: 4.15.1
+  repo: oci://ghcr.io/forkline/helm-charts
+  version: 2026.12.16
   releaseName: ingress-nginx
```

Kustomize appends the chart name to an `oci://` repository, as for Envoy Gateway
(`repo: oci://docker.io/envoyproxy`). Keep `releaseName`, namespace and values unchanged: the resource names
must stay the same so ArgoCD updates objects in place instead of replacing them.

Check the render before pushing:

```bash
kubectl kustomize --enable-helm --load-restrictor LoadRestrictionsNone argocd/apps/infra/ingress-nginx/overlays/nas > /tmp/ingress-nginx-new.yaml
```

```bash
grep -n "image:" /tmp/ingress-nginx-new.yaml
```

Expect three `ghcr.io/forkline/ingress-nginx/...@sha256:` lines and no `registry.k8s.io` ones. In the PR,
review the `rendered` branch diff (Source Hydrator): it should show the same three image lines, the
`optional: false` line and chart version labels, nothing else.

## Step 3: rollout

Merge the PR. ArgoCD hydrates `main` into `rendered/nas/infra/ingress-nginx` and syncs:

1. The certgen hook Jobs run with the new image: `ingress-nginx-admission-create` creates Secret
   `ingress-nginx-admission` only if it is missing (it exists, so the webhook certificate stays the same), and
   `ingress-nginx-admission-patch` writes its CA into the ValidatingWebhookConfiguration again.
2. The DaemonSet rolls: with Step 0 the new pod starts next to the old one, which then drains for up to
   300 s; without Step 0 the old pod stops first.

Watch it:

```bash
kubectl --context sm4 -n argocd get application infra-ingress-nginx-nas -w
```

```bash
kubectl --context sm4 -n ingress-nginx rollout status ds/ingress-nginx-controller --timeout=10m
```

```bash
kubectl --context sm4 -n ingress-nginx get pods,jobs
```

## Step 4: verification

1. Version: the log names the fork release.

```bash
kubectl --context sm4 -n ingress-nginx logs ds/ingress-nginx-controller | grep -m3 -E "Release|Build|nginx version"
```

2. Every hostname answers as before:

```bash
for h in $(kubectl --context sm4 get ingress -A -o jsonpath='{range .items[*]}{range .spec.rules[*]}{.host}{"\n"}{end}{end}' | sort -u); do printf "%-45s %s\n" "$h" "$(curl -sk -o /dev/null -m 8 -w '%{http_code}' --resolve "$h:443:192.168.20.1" "https://$h/")"; done > ingress-after.txt
```

```bash
diff ingress-baseline.txt ingress-after.txt && echo "no change"
```

3. The admission webhook works (it fails closed, so a broken webhook blocks every Ingress change):

```bash
kubectl --context sm4 -n ingress-nginx create ingress webhook-check --class nginx --rule "webhook-check.invalid/=none:80" --dry-run=server -o name
```

4. No configuration errors after the reload:

```bash
kubectl --context sm4 -n ingress-nginx logs ds/ingress-nginx-controller --since 15m | grep -iE "error|emerg|failed" | grep -v "Error getting" | head
```

5. Things only this controller serves: open ArgoCD, check that External Secrets still read Vault
   (`kubectl --context sm4 get externalsecrets -A`), and on metal1 (when it is on) that an image pull through
   Nexus works.

6. The `whitelist-source-range` Ingresses still refuse an address outside their list.

## Rollback

Normal path: revert the PR on `main`. ArgoCD hydrates and syncs back to `4.15.1`; the resource names are the
same, so it is an in-place image change again.

If the controller is down, the ArgoCD UI is unreachable too (it is behind this controller), but ArgoCD
itself keeps pulling from GitHub and needs no ingress, so the revert still applies. Speed it up by asking for a
refresh instead of waiting for the next poll:

```bash
kubectl --context sm4 -n argocd annotate application infra-ingress-nginx-nas argocd.argoproj.io/refresh=hard --overwrite
```

Do not change the image by hand: the `infra-ingress-nginx` ApplicationSet re-applies the Application's sync
policy, and self-heal then puts the image from `rendered` straight back. Git is the only rollback that sticks.

Upstream images stay available on registry.k8s.io, so the rollback does not depend on the fork.

## After the migration

### Renovate

Renovate reads the date versions as semver: `2026.12.16 -> 2026.12.24` is a patch (automerged by the
"Auto merge helm deps" rule), a new month is a minor, a new year a major (PR only). This controller fronts
ArgoCD, Vault and the metal1 image mirrors, so consider giving it a PR every time, like Vault:

```json
{
  "description": "ingress-nginx fronts ArgoCD, Vault and the Nexus mirrors: every bump gets a PR and a human",
  "matchDatasources": ["helm"],
  "matchDepNames": ["ingress-nginx"],
  "automerge": false
}
```

Forkline releases roughly weekly, mostly dependency updates.

### Snippet annotations

`values-nas.yaml` sets `allow-snippet-annotations: "true"`, but no Ingress uses a snippet annotation. Snippets
let anyone who can create an Ingress inject NGINX configuration, which was the root of the worst ingress-nginx
CVEs. As a separate change after the migration, remove the `config:` block from `values-nas.yaml` (the chart
default is `false`), then repeat the Step 4 checks.

### Longer term

The fork exists to keep existing installations safe; it adds nothing new. For new hostnames, the Gateway API
setups on metal1 (see [gateway-api-metal1.md](gateway-api-metal1.md)) show the alternatives.
