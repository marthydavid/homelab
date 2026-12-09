# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 70618698dec4449482573b3b4c180b279c44f7d7
kustomize build ./argocd/apps/okd/ingress-operator --enable-helm --load-restrictor LoadRestrictionsNone
```
