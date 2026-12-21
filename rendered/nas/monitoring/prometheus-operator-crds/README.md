# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 79137df8c2707a6017ce1d2b0a041b272d60b2b1
kustomize build ./argocd/apps/monitoring/prometheus-operator-crds/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
