# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 65fcafd93d9e5003b24e7733f520bde59471a934
kustomize build ./argocd/apps/truenas/sonarr/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
