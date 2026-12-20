# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout beab8eeaf7070a964499c22db904c571c9799e24
kustomize build ./argocd/apps/games/minecraft/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
