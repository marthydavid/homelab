# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout dbe788c31dc0f522e8a550a00ab7221f20bce416
kustomize build ./argocd/apps/infra/squid/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
