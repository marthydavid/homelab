# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout febf2644f815a6c03d166439b1d6a0118bff2a65
kustomize build ./argocd/apps/ollama/open-webui/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
