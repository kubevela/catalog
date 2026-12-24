An ExternalSecret copies values from a store into a Kubernetes Secret, named after the component unless `secretName`
says otherwise, and keeps it in step. `data` maps each key of the Secret to a key in the store, and a property of it
for a structured secret; `dataFrom` takes every key of a structured secret, or every secret a search finds, at once.

`refresh` says when it reads the store again: `Periodic` (the default) every `refreshInterval`, `OnChange` only when
the component's properties change, `CreatedOnce` never after the first time. To have it read the store now, rather than
at the next interval, use the `sync-secret` workflow step.

The Secret belongs to the ExternalSecret (`creationPolicy: Owner`), so deleting the component deletes it too. With
`namespaces`, the component makes a ClusterExternalSecret instead, which writes the same Secret into each namespace
named or selected, from a ClusterSecretStore.

The status says when the Secret was last synced, or why it couldn't be, in External Secrets' words.

## Examples

### A database password, read every 15 minutes

The `shop-db` Secret gets `password` from the `password` property of `shop/db` in the store.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-db
      type: external-secrets/v1alpha1/external-secret
      properties:
        store:
          name: shop-secrets
        refreshInterval: 15m
        data:
          - key: password
            remoteKey: shop/db
            property: password
```

### The same Secret in every team namespace

A registry pull secret, written as a `kubernetes.io/dockerconfigjson` Secret into each namespace labelled `team`
present, from the `platform` ClusterSecretStore.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: registry-pull
  namespace: vela-system
spec:
  components:
    - name: registry-pull
      type: external-secrets/v1alpha1/external-secret
      properties:
        store:
          name: platform
          kind: ClusterSecretStore
        secretType: kubernetes.io/dockerconfigjson
        data:
          - key: .dockerconfigjson
            remoteKey: registry/pull
        namespaces:
          selector:
            team: present
```
