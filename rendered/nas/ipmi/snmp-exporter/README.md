# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 44cb1e1f020990cde2cb792fe849125a58921b39
kustomize build ./argocd/apps/ipmi/snmp-exporter/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
