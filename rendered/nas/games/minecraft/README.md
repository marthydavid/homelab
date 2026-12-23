# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout a591d855350763fde6e841a59075f166d28a1529
kustomize build ./argocd/apps/games/minecraft/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
