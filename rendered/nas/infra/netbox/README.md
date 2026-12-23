# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 2bf2611c1cee2c7d214ccf20d6fb7d080e0e6563
kustomize build ./argocd/apps/infra/netbox/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
