# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout a8b3096b784371d204549257d4d6abe214ee04bb
kustomize build ./argocd/apps/global-apps/cert-manager/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
