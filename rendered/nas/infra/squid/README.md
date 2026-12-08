# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 8b92e65da287b4e7467e3c2f4930eb6918ef99e4
kustomize build ./argocd/apps/infra/squid/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
