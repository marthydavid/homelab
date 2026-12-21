# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 63cc5e183ed46158852f239a69da9a8101c7df1a
kustomize build ./argocd/apps/ollama/open-webui/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
