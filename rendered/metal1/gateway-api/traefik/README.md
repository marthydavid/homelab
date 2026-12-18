# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 9d77cef0653c9ca6ef4b5c69c6de624521a31a9a
kustomize build ./argocd/apps/gateway-api/traefik --enable-helm --load-restrictor LoadRestrictionsNone
```
