# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 2aa457d764862b7603972c3566cfdf4ff03b78cb
kustomize build ./argocd/apps/gateway-api/haproxy-unified-gateway --enable-helm --load-restrictor LoadRestrictionsNone
```
