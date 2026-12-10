# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 97667416947abd19f04510134daee048814b256e
kustomize build ./argocd/apps/gateway-api/envoy-gateway --enable-helm --load-restrictor LoadRestrictionsNone
```
