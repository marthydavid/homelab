# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout d6ce4ba7525f4ac7987ff991043eb9ec35bdfc8b
kustomize build ./argocd/apps/okd/openshift-storage --enable-helm --load-restrictor LoadRestrictionsNone
```
