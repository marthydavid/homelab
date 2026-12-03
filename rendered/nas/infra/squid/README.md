# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 62c747a3e4e1694c37f2f6ae15934ea1f6395e2e
kustomize build ./argocd/apps/infra/squid/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
