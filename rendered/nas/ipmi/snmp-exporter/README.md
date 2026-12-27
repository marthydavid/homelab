# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout 223c496f07530ae88e303f164334d2abb5dda670
kustomize build ./argocd/apps/ipmi/snmp-exporter/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
