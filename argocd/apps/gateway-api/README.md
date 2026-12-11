# Gateway API on metal1

Three Gateway API implementations side by side on metal1 (OKD 5.1, Gateway API **v1.7.0 experimental**), each
serving nginx "colour" demos over HTTPS with client certificate (mTLS) authentication, a Subject check and
source IP allow/deny lists. Everything here is deployed by ArgoCD; nothing is installed by hand.

| GatewayClass | Implementation | Version | Gateways | Colours |
|---|---|---|---|---|
| `haproxy` | HAProxy Unified Gateway (HUG) | 1.1.3 | `blue-yellow` 192.168.22.10, `green` .11 | blue, yellow, green |
| `traefik` | Traefik Proxy | v3.8.1 | `red-gray` 192.168.22.20, `brown` .21 | red, gray, brown |
| `envoy` | Envoy Gateway | v1.10.1 | `purple-orange` 192.168.22.30, `pink` .31 | purple, orange, pink |

Every colour is `https://<colour>.gw.metal1.okd.marthy.xyz/`. Background, upgrade notes and design decisions are in
[`docs/gateway-api-metal1.md`](../../../docs/gateway-api-metal1.md).

## Layout

| Directory | ArgoCD app | Contents |
|---|---|---|
| [`crds/`](crds/) | `gateway-api-crds-metal1` | Gateway API v1.7.0 experimental CRDs (never pruned) |
| [`haproxy-unified-gateway/`](haproxy-unified-gateway/) | `gateway-api-haproxy-unified-gateway-metal1` | One HUG release per Gateway, GatewayClass, HugConf/Global (maxconn, trusted Backend CR namespaces) |
| [`traefik/`](traefik/) | `gateway-api-traefik-metal1` | One Traefik with an entrypoint pair per Gateway, kubernetesCRD provider for Middlewares |
| [`envoy-gateway/`](envoy-gateway/) | `gateway-api-envoy-gateway-metal1` | Envoy Gateway controller, GatewayClass, SCC for the Envoy pods |
| [`demo-colors/`](demo-colors/) | `gateway-api-demo-colors-metal1` | Gateways, wildcard certificate, colour apps, client certificates, auth and IP policies |
| [`projects/`](projects/) | `gateway-api-projects-metal1` | Project gateway pattern lab: client registry (`registry.json` + `generate.py`), one Gateway set per project, HTTPS with CA + CN at the gateway, raw TLS passthrough with per-site IPs, Erlang test app |

Supporting pieces outside this directory, all in `argocd/apps/okd/`:

| Directory | Role here |
|---|---|
| `ingress-operator/` | `Ingress/cluster` `spec.gatewayAPI.managementMode: Unmanaged`, so the OKD ingress operator gives up the Gateway API CRDs |
| `metallb-operator/` | BGP pool `gateways` 192.168.22.0/24, advertised as /32s to the CRS354 |
| `cert-manager-operator/` | DNS-01 via Route53, client CA `gateway-client-ca`, trust-manager Bundle |
| `external-dns-operator/` | ExternalDNS `gateways`, writes the colour A records to Route53 |

## Architecture

```mermaid
flowchart LR
    client(["Client<br/>192.168.0.0/16"])
    r53[("Route53<br/>marthy.xyz")]
    crs["CRS354<br/>BGP peer"]

    client -. "DNS lookup" .-> r53
    client --> crs

    subgraph metal1["metal1 OKD 5.1"]
        direction LR
        subgraph lb["MetalLB pool gateways 192.168.22.0/24"]
            ip10["192.168.22.10"]
            ip11["192.168.22.11"]
            ip20["192.168.22.20"]
            ip21["192.168.22.21"]
            ip30["192.168.22.30"]
            ip31["192.168.22.31"]
        end

        subgraph hug["HAProxy Unified Gateway"]
            gby["Gateway blue-yellow"]
            ggr["Gateway green"]
        end
        subgraph trf["Traefik"]
            grg["Gateway red-gray"]
            gbr["Gateway brown"]
        end
        subgraph env["Envoy Gateway"]
            gpo["Gateway purple-orange"]
            gpk["Gateway pink"]
        end

        ip10 --> gby
        ip11 --> ggr
        ip20 --> grg
        ip21 --> gbr
        ip30 --> gpo
        ip31 --> gpk

        gby --> blue["blue"] & yellow["yellow"]
        ggr --> green["green"]
        grg --> red["red"] & gray["gray"]
        gbr --> brown["brown"]
        gpo --> purple["purple"] & orange["orange"]
        gpk --> pink["pink"]
    end

    crs -- "BGP /32 routes" --> lb

    classDef c_blue fill:#3b82f6,color:#fff,stroke:#1e40af
    classDef c_yellow fill:#facc15,color:#000,stroke:#a16207
    classDef c_green fill:#22c55e,color:#fff,stroke:#15803d
    classDef c_red fill:#ef4444,color:#fff,stroke:#991b1b
    classDef c_gray fill:#9ca3af,color:#000,stroke:#4b5563
    classDef c_brown fill:#92400e,color:#fff,stroke:#451a03
    classDef c_purple fill:#a855f7,color:#fff,stroke:#6b21a8
    classDef c_orange fill:#f97316,color:#fff,stroke:#9a3412
    classDef c_pink fill:#ec4899,color:#fff,stroke:#9d174d
    class blue c_blue
    class yellow c_yellow
    class green c_green
    class red c_red
    class gray c_gray
    class brown c_brown
    class purple c_purple
    class orange c_orange
    class pink c_pink
```

Each Gateway has its own LoadBalancer Service and IP (`externalTrafficPolicy: Local`, so the gateways see the real
client IP). HTTPRoutes attach through the namespace label `gateway.marthy.xyz/gateway=<gateway>`.

How each implementation turns Gateways into pods:

| Implementation | Pods and Services |
|---|---|
| HUG | One Helm release per Gateway (`--gateway-ns-name`), because HUG puts every listener it serves on one Service |
| Traefik | One instance; each Gateway gets its own entrypoints (listener port = entrypoint port: 8000/8443 for red-gray, 8001/8444 for brown) and its own Service |
| Envoy Gateway | The controller creates one Envoy Deployment and Service per Gateway in `envoy-gateway-system`; IP and DNS settings come from the `EnvoyProxy` referenced by the Gateway |

## Deployment order

ArgoCD dry-runs every resource of an app before applying it, and while the OKD ingress operator owns the Gateway API
CRDs its admission policy rejects any change to them. So the switch to `Unmanaged` is its own app and must sync first.

```mermaid
flowchart TD
    ing["okd-ingress-operator-metal1<br/>managementMode: Unmanaged"]
    crds["gateway-api-crds-metal1<br/>Gateway API v1.7.0 experimental"]
    mlb["okd-metallb-operator-metal1<br/>pool gateways"]
    cm["okd-cert-manager-operator-metal1<br/>client CA, trust-manager"]
    edns["okd-external-dns-operator-metal1"]
    hugapp["HAProxy Unified Gateway"]
    trfapp["Traefik"]
    envapp["Envoy Gateway"]
    demo["gateway-api-demo-colors-metal1<br/>Gateways, routes, policies"]

    ing --> crds
    crds --> hugapp & trfapp & envapp
    hugapp & trfapp & envapp --> demo
    mlb --> demo
    cm --> demo
    demo -. "labelled Services" .-> edns
```

The demo app retries until the controllers' CRDs (`EnvoyProxy`, `Middleware`, `Backend`, ...) exist.

## Certificates and DNS

```mermaid
flowchart LR
    subgraph cm["cert-manager namespace"]
        ss["Issuer selfsigned"] --> ca["Certificate gateway-client-ca<br/>ECDSA P-384, 10y"]
        ca --> cai["ClusterIssuer gateway-client-ca"]
        ca --> bundle["trust-manager Bundle<br/>ca.crt only"]
    end

    le["ClusterIssuer letsencrypt-prod<br/>DNS-01 Route53"]

    subgraph cg["color-gateways namespace"]
        wild["Secret gw-wildcard-tls<br/>*.gw.metal1.okd.marthy.xyz"]
        cacm["ConfigMap gateway-client-ca"]
        apple["Secret gw-client-apple<br/>CN=apple"]
        pear["Secret gw-client-pear<br/>CN=pear"]
        gws["6 Gateways<br/>https listener"]
    end

    le --> wild
    cai --> apple & pear
    bundle -- "namespaces labelled<br/>gateway.marthy.xyz/client-ca=true" --> cacm
    wild -- "certificateRefs" --> gws
    cacm -- "tls.frontend.default.validation" --> gws

    svc["Gateway LoadBalancer Services<br/>external-dns.marthy.xyz/publish=true"] --> edns["ExternalDNS gateways"] --> r53[("Route53<br/>A records")]
```

- All keys are ECDSA P-384. TLS 1.3 key exchange negotiates X25519MLKEM768 by default on all three implementations.
- cert-manager checks DNS-01 propagation only through cluster DNS (`172.30.0.10`), since the restricted metal1 network
  cannot reach the Route53 nameservers.
- The ExternalDNS operator cannot read HTTPRoutes. It reads the labelled gateway Services, whose
  `external-dns.alpha.kubernetes.io/hostname` annotation lists the hostnames. Change it when you change a route hostname.

## Request path

Plain HTTP on every Gateway only answers `301` to HTTPS. On HTTPS a request passes these checks in order:

```mermaid
flowchart TD
    req(["HTTPS request"]) --> tls{"Client certificate<br/>signed by gateway-client-ca?"}
    tls -- "no" --> rej1["TLS handshake rejected"]
    tls -- "yes" --> ip{"Source IP"}
    ip -- "in 172.16.0.0/24" --> d1["403"]
    ip -- "not in 192.168.0.0/16" --> d2["403"]
    ip -- "allowed" --> cn{"Subject CN=apple?"}
    cn -- "no" --> d3["403 Traefik<br/>404 Envoy"]
    cn -- "yes" --> nginx(["nginx colour pod<br/>200"])

    classDef deny fill:#fee2e2,stroke:#b91c1c,color:#7f1d1d
    classDef ok fill:#dcfce7,stroke:#15803d,color:#14532d
    class rej1,d1,d2,d3 deny
    class nginx ok
```

HUG 1.1 accepts `spec.tls.frontend` but does not enforce it, so blue, yellow and green skip the certificate and
Subject checks; only the IP lists apply there.

How each check is built:

| Check | HAProxy Unified Gateway | Traefik | Envoy Gateway |
|---|---|---|---|
| Client certificate | not supported | Gateway `spec.tls.frontend` | Gateway `spec.tls.frontend` |
| IP allowlist 192.168.0.0/16 | Backend CR `ip-access` (`deny unless src`) | Middleware `ip-allowlist` | SecurityPolicy `ip-access`, `defaultAction: Deny` |
| IP denylist 172.16.0.0/24 | Backend CR `ip-access` (`deny if src`) | nginx `client-cert-authz` (`geo`), as Traefik has no deny-list middleware | SecurityPolicy `ip-access` deny rule |
| Subject CN=apple | not possible | Middlewares `client-cert-info` (passTLSClientCert) and `client-cert-authz` (forwardAuth to nginx) | ClientTrafficPolicy sets `X-Forwarded-Client-Cert`, the HTTPRoute matches `Subject="CN=apple"` |

On Traefik the Subject check is a forwardAuth call:

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant T as Traefik red-gray
    participant A as nginx client-cert-authz
    participant R as nginx red

    C->>T: TLS handshake with client certificate
    T->>T: verify against gateway-client-ca
    C->>T: GET / Host red.gw.metal1.okd.marthy.xyz
    T->>T: ipAllowList 192.168.0.0/16
    T->>T: passTLSClientCert sets X-Forwarded-Tls-Client-Cert-Info
    T->>A: forwardAuth with X-Forwarded-For and cert info
    alt CN=apple and IP not denied
        A-->>T: 204
        T->>R: proxy request
        R-->>C: 200
    else otherwise
        A-->>T: 403
        T-->>C: 403
    end
```

On Envoy Gateway the IP lists are a SecurityPolicy and the Subject check is plain route matching:

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant E as Envoy purple-orange
    participant P as nginx purple

    C->>E: TLS handshake with client certificate
    E->>E: verify against gateway-client-ca
    C->>E: GET / Host purple.gw.metal1.okd.marthy.xyz
    E->>E: SecurityPolicy ip-access, deny 172.16.0.0/24, allow 192.168.0.0/16
    alt IP not allowed
        E-->>C: 403
    else IP allowed
        E->>E: ClientTrafficPolicy replaces X-Forwarded-Client-Cert with Subject of the verified cert
        alt HTTPRoute header match Subject="CN=apple"
            E->>P: proxy request
            P-->>C: 200
        else no route matches
            E-->>C: 404
        end
    end
```

On HAProxy Unified Gateway only the IP lists apply, as `http-request` rules from the Backend CR:

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant H as HAProxy blue-yellow
    participant B as nginx blue

    C->>H: TLS handshake, no client certificate requested
    C->>H: GET / Host blue.gw.metal1.okd.marthy.xyz
    H->>H: Backend CR ip-access, deny if src 172.16.0.0/24, deny unless src 192.168.0.0/16
    alt IP allowed
        H->>B: proxy request
        B-->>C: 200
    else denied
        H-->>C: 403
    end
```

Both Traefik and Envoy Gateway overwrite the client-supplied certificate header, so a client cannot fake `CN=apple`
by sending the header itself.

## Try it

```bash
kubectl -n color-gateways get secret gw-client-apple -o jsonpath='{.data.tls\.crt}' | base64 -d > apple.crt
```

```bash
kubectl -n color-gateways get secret gw-client-apple -o jsonpath='{.data.tls\.key}' | base64 -d > apple.key
```

```bash
curl --cert apple.crt --key apple.key https://red.gw.metal1.okd.marthy.xyz/
```

Expected results from a client in 192.168.0.0/16 (verified 2026-12-10):

| Colours | apple | pear | no certificate |
|---|---|---|---|
| red, gray, brown (Traefik) | 200 | 403 | handshake rejected |
| purple, orange, pink (Envoy) | 200 | 404 | handshake rejected |
| blue, yellow, green (HUG) | 200 | 200 | 200 |

From a pod in the cluster network (10.128.0.0/14) every colour answers 403, as that range is not on the allowlist.
Delete the extracted key afterwards.

## Upgrading

The Gateway API CRDs, Traefik and HUG move together: each HUG release supports exactly one Gateway API version. The
CRD URL in [`crds/kustomization.yaml`](crds/kustomization.yaml) and the HUG CRD tag in
[`haproxy-unified-gateway/kustomization.yaml`](haproxy-unified-gateway/kustomization.yaml) are not tracked by
Renovate. Envoy Gateway's chart bundles its own Gateway API CRDs and a safe-upgrades admission policy; both are
removed in [`envoy-gateway/kustomization.yaml`](envoy-gateway/kustomization.yaml) and must stay removed.
