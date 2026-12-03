# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 35aff81c14d9e838838a259d37b2e25edb4fca2d
kustomize build ./argocd/apps/infra/squid/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
