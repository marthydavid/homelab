# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout a87438642d34fa4beebc3817c139f46fb4535faa
kustomize build ./argocd/apps/okd/cert-manager-operator --enable-helm --load-restrictor LoadRestrictionsNone
```
