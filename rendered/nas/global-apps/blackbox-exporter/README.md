# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 1fcd745fec86e2beb7afd0309f3d7248ebd4d1a5
kustomize build ./argocd/apps/global-apps/blackbox-exporter/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
