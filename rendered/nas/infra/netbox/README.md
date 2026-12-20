# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout e2fff97322abc24d8681701b19ad72259e15f8ef
kustomize build ./argocd/apps/infra/netbox/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
