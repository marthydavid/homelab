# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 0a91e957d10f8fc07d1d0cd4a3e49c0d8a0b124b
kustomize build ./argocd/apps/truenas/sonarr/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
