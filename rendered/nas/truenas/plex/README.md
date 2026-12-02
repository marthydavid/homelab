# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 67e454655a240ad5973f0a74340da3db05d3278d
kustomize build ./argocd/apps/truenas/plex/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
