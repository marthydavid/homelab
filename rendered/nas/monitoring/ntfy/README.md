# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 1e275646b64825b287ba6c4cab024c1d1e0ad96a
kustomize build ./argocd/apps/monitoring/ntfy/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
