# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 40029a0365ef3d2e48d40579df90a8fe6d645826
kustomize build ./argocd/apps/truenas/immich/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
