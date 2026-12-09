# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 71cd431858c3d1a1fb544236b208c5fab17c96ee
kustomize build ./argocd/apps/gateway-api/demo-colors --enable-helm --load-restrictor LoadRestrictionsNone
```
