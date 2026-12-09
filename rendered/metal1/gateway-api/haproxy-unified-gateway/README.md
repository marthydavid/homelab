# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 22199c7adf54692efdfe2d9cf32d6abcec8fb519
kustomize build ./argocd/apps/gateway-api/haproxy-unified-gateway --enable-helm --load-restrictor LoadRestrictionsNone
```
