# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout f0ad39d9f630a45a47893dbc7ac22b8d0e2792e3
kustomize build ./argocd/apps/truenas/arr-notifications/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
