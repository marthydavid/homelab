# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 24f271e84b855a43c769eef210b8b9fcaadbb9f7
kustomize build ./argocd/apps/gateway-api/demo-colors --enable-helm --load-restrictor LoadRestrictionsNone
```
