# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout c31e1097f89794915d644bbdc813108b644c0e90
kustomize build ./argocd/apps/global-apps/ddns-route53/overlays/nas --enable-helm --load-restrictor LoadRestrictionsNone
```
