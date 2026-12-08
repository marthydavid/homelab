# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout f2132776196300b7c4d9e7c92cec42d7da677c56
kustomize build ./argocd/apps/truenas/tautulli/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
