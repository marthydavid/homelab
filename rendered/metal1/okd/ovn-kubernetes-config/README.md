# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 68f6ca1e86fdb491cfab2d5b5e7836b2a7822d41
kustomize build ./argocd/apps/okd/ovn-kubernetes-config --enable-helm --load-restrictor LoadRestrictionsNone
```
