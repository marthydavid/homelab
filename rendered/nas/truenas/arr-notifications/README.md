# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 09eaaefe138ec9a60583e4b3c00a2193e63fb044
kustomize build ./argocd/apps/truenas/arr-notifications/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
