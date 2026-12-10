# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 4d27332db76692ed4999364beacc62d41ff6a6fc
kustomize build ./argocd/apps/gateway-api/haproxy-unified-gateway --enable-helm --load-restrictor LoadRestrictionsNone
```
