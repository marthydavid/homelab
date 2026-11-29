# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 5fd26bf88dc590b4a0e3c37c1cf90a054d519ec8
kustomize build ./argocd/apps/truenas/arr-notifications/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
