# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 5c245bfe48c6e1309221211bbcce56c88062b354
kustomize build ./argocd/apps/monitoring/ntfy-alertmanager/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
