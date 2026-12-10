# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 558a89bdfe10f3dda3615559abc766ff636df7b3
kustomize build ./argocd/apps/gateway-api/demo-colors --enable-helm --load-restrictor LoadRestrictionsNone
```
