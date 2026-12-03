# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout f63ebfb98064b00718cb0dfabefea5ad87d0d618
kustomize build ./argocd/apps/infra/squid/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
