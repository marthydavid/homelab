# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout b0d3172a6d80f3db2d2fb95438d88c26db37a566
kustomize build ./argocd/apps/infra/netbox/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
