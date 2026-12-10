# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 47ca1ae3f647fcdf2eeb5c2d1c61e58629e97007
kustomize build ./argocd/apps/gateway-api/demo-colors --enable-helm --load-restrictor LoadRestrictionsNone
```
