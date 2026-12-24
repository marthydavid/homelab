# Manifest Hydration

To hydrate the manifests in this repository, run the following commands:

```shell
git clone https://github.com/marthydavid/homelab
# cd into the cloned directory
git checkout c017162e62150dabf115733ea7b9649db0d2b51e
kustomize build ./argocd/apps/gateway-api/haproxy-unified-gateway --enable-helm --load-restrictor LoadRestrictionsNone
```
