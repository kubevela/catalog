A PushSecret goes the other way to an ExternalSecret: it writes a Kubernetes Secret's keys into one or more stores, so
something outside the cluster can read them. Name the Secret in `secret`, or a generator in `generator` to push a value
it makes. Each entry of `data` sends one key, or with no `key` the whole Secret, to `remoteKey` in each store.

`updatePolicy: IfNotExists` leaves a value already in the store alone. With `deletionPolicy: Delete` the values are
removed from the stores when the component goes; by default they stay.

## Example

The password the `password` example made goes to `shop/db-admin` in the `platform` ClusterSecretStore, so the DBA team's
tooling can read it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-db-password-copy
      type: external-secrets/v1alpha1/push-secret
      properties:
        stores:
          - name: platform
            kind: ClusterSecretStore
        secret: shop-db-password
        data:
          - key: password
            remoteKey: shop/db-admin
```
