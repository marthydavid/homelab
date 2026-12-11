# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout b1e828d6136239a9f614501d8da67c5e68739f06
kustomize build ./argocd/apps/okd/metallb-operator --enable-helm --load-restrictor LoadRestrictionsNone
```
