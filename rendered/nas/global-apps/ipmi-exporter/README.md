# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout c4390e9de11a456b1e5d668d60392b06b89c99a4
kustomize build ./argocd/apps/global-apps/ipmi-exporter/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
