# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout e64eff4b809241685c00f64c588fd92c43821792
kustomize build ./argocd/apps/truenas/tautulli/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
