# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout c0f36199433d2ea8525017b1c9bb3da0227f331d
kustomize build ./argocd/apps/truenas/sonarr/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
