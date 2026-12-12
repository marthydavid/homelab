# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 092654ec19f8d52f071a580d1ca9fac381230ce0
kustomize build ./argocd/apps/database/operator/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
