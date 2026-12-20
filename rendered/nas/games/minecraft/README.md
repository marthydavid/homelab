# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout ad1b7fda961a2724782dc91bd490da9a4cbfc006
kustomize build ./argocd/apps/games/minecraft/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
