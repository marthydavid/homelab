# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout b39478c7ddd096931c168841e9dde36c5e64f1bf
kustomize build ./argocd/apps/okd/external-dns-operator --enable-helm --load-restrictor LoadRestrictionsNone
```
