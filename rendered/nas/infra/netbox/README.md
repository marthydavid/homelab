# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 60f73f220390a22fb5a9ffee78dc5305360b303f
kustomize build ./argocd/apps/infra/netbox/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
