# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout c326e4849736febbbee3d9c8d15d908427168131
kustomize build ./argocd/apps/vault/vault/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
