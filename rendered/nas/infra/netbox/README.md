# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 9af6b3f299079c5acf79d0adc84d50bb295f7666
kustomize build ./argocd/apps/infra/netbox/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
