# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout b6d815b4f581ca04769e54b3805536c56eeefe80
kustomize build ./argocd/apps/monitoring/ntfy/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
