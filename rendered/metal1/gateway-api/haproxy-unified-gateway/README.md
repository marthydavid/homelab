# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout fa53cabde82df8cccd4999b06add88b28453ab59
kustomize build ./argocd/apps/gateway-api/haproxy-unified-gateway --enable-helm --load-restrictor LoadRestrictionsNone
```
