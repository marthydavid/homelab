# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 95b9adad9ed8890f8e7a7db16ea140f7b0402b92
kustomize build ./argocd/apps/games/minecraft/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
