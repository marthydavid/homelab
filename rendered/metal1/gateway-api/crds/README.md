# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout ea05030e0b822f9eead54eba0c1369419e57e67f
kustomize build ./argocd/apps/gateway-api/crds --enable-helm --load-restrictor LoadRestrictionsNone
```
