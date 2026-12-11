# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout d28fcaae31629b8ff5aa736a802b8720a747862c
kustomize build ./argocd/apps/gateway-api/traefik --enable-helm --load-restrictor LoadRestrictionsNone
```
