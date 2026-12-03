# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout a1b721be4f8bdc5646ad9f4d38794e03ecc8f9a3
kustomize build ./argocd/apps/global-apps/blackbox-exporter/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
