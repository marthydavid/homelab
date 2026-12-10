# metal1 restricted network

VLAN 11 (metal1, `192.168.11.0/24`) has no direct internet path. Images come from the Nexus mirrors on
sm4, and a short list of non-registry hosts goes through Squid on sm4. This is not air-gapped: Nexus is a
pull-through cache and reaches the upstream registries on demand.

## Why one Nexus host per registry
Digest pulls are content-addressed and cannot collide, but tag pulls can: a shared `group` repo resolves
`name:tag` from whichever member answers first. Each upstream therefore has its own Nexus repo, connector
and ingress host (`<registry>.nexus.marthy.xyz`), and the `group` repo is not a mirror target.

| Source registry | Nexus host | Defined in |
|---|---|---|
| quay.io | quay-io.nexus.marthy.xyz | `argocd/apps/infra/nexus/values.yaml` |
| docker.io | docker-io.nexus.marthy.xyz | same |
| ghcr.io | ghcr-io.nexus.marthy.xyz | same |
| mirror.gcr.io | mirror-gcr-io.nexus.marthy.xyz | same |
| registry.access.redhat.com | access-redhat-com.nexus.marthy.xyz | same |
| registry.redhat.io | registry-redhat-io.nexus.marthy.xyz | `argocd/apps/infra/nexus/nexus-redhat-proxy.yaml` |
| registry.ci.openshift.org | registry-ci-openshift-org.nexus.marthy.xyz | `argocd/apps/infra/nexus/values.yaml` (connector port name `registry-ci`) |

`registry.redhat.io` needs authentication. The credential is in Vault (`secret/nexus-redhat`, `username` and
`password`), read by an ExternalSecret, and a PostSync Job creates the proxy repo through the Nexus REST API
so the username never lands in this public repo. Kubernetes port names are limited to 15 characters (the
connector ports are named `access-rh` and `redhat-io`).

## What is where
- **Nexus** (ArgoCD app `infra-nexus-nas`): the repos, connectors and ingress hosts above, a 30 day cleanup
  policy for cached images, and the admin password from Vault (`secret/nexus`).
- **metal1 mirror sets** (ArgoCD app `okd-image-mirrors-metal1`, `argocd/apps/okd/image-mirrors/`): an
  `ImageDigestMirrorSet` and an `ImageTagMirrorSet` mapping each source above to its Nexus host. Changing
  them causes one rolling MachineConfig update of the masters (about 9 minutes, no reboot). The default
  `mirrorSourcePolicy` stays, so the source is contacted if the mirror fails, and Squid decides if that works.
- **Squid** runs in the nas k3s cluster (ArgoCD app `infra-squid-nas`, `argocd/apps/infra/squid/`, StatefulSet with a
  cache volume, LoadBalancer `192.168.20.10:3128`, `externalTrafficPolicy: Local` to keep the client IP). The allowlist
  is `base/squid.conf`. The text below describes the former host squid on sm4 (`192.168.10.20`), same rules:
  `/etc/squid/conf.d/00-metal1-restricted.conf` must sort before
  `debian.conf`, which holds `http_access allow localnet`. It allows `192.168.11.0/24` only to
  `acme-v02.api.letsencrypt.org`, `login.microsoftonline.com`, `registry.ci.openshift.org` (the CVO image),
  the OKD update graph and telemetry hosts (`amd64.origin.releases.ci.openshift.org`, `api.openshift.com`,
  `infogw.api.openshift.com`, `console.redhat.com`, `cloud.openshift.com`), `route53.amazonaws.com`
  (cert-manager and external-dns), and for the argo-cd#27917 repro vcluster `github.com` and ECR Public.
  Everything else is `TCP_DENIED`. Undo: delete the file and `systemctl reload squid`.
- **hAP** (`192.168.0.1`, not in git): the rule `lab egress: default deny for VLAN 11` drops
  `192.168.11.0/24` to the WAN except the NTP and DNS allows next to it, logged with prefix
  `vlan11-egress-drop`. The DNS allows (udp and tcp 53) go to the address list `lab-dns-servers`: the
  resolvers `1.1.1.1` and `1.0.0.2`, plus the Route53 nameservers of `marthy.xyz` (`ns-915.awsdns-50.net`,
  `ns-1028.awsdns-00.org`, `ns-1574.awsdns-04.co.uk`, `ns-186.awsdns-23.com`, as FQDN entries) for
  cert-manager's DNS-01 propagation check. The CRS354 only keeps the inter-VLAN allows and the hardware fasttrack rule.
- **Repro vcluster** (`vcluster-argocd-27917`): its repo-servers need `HTTPS_PROXY=http://192.168.10.20:3128`
  because pods do not inherit the cluster proxy. That is set live on the Deployments and is lost on a helm
  upgrade of the repro.

## Checks
- Pull an image nothing has cached in a throwaway namespace and look for it in the Nexus repo and for the
  absence of metal1 requests in `/var/log/squid/access.log`.
- Squid denies from metal1: `awk '$3 ~ /^192\.168\.11\./ && $4 ~ /TCP_DENIED/'` on the access log.
- hAP drops: `/log print where message~"vlan11-egress-drop"`.

## Open
- The OKD update graph and telemetry hosts are still allowed. Disable telemetry and the CVO upstream to drop them.
- Rotating `secret/nexus` in Vault does not change the running Nexus password; it is only applied on first init.
