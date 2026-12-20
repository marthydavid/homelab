# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 55d4565d0ca5dfb09c22223d2c0c71cadfcd8459
kustomize build ./argocd/apps/games/minecraft/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
