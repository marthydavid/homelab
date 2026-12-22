# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 767015c9eef8ceef9f8fdb400fc5d70e83ee1696
kustomize build ./argocd/apps/vault/vault/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
