# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 1a8222246f6b6e36b7279c926ae6265f65f09670
kustomize build ./argocd/apps/okd/ovn-kubernetes-config --enable-helm --load-restrictor LoadRestrictionsNone
```
