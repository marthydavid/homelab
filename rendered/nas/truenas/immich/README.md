# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout a5be2444909408b348e65ac62688947828524d43
kustomize build ./argocd/apps/truenas/immich/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
