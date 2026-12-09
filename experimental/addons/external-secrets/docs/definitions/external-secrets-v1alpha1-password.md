Makes a random password, with External Secrets' Password generator, into a Secret named after the component. Nothing
outside the cluster knows it, so it suits a credential that two components of one Application share, such as a
database's and the service that signs in to it.

By default it is made once and never changes: the ExternalSecret refreshes `CreatedOnce` and the Secret is immutable.
`rotateEvery` makes a new one at that interval instead, and whatever reads it must then pick up the change. `keep`
leaves the Secret behind when the component goes, for data that outlives the Application.

To save it in a store as well, push the Secret with a `push-secret` component.

## Example

A 32 character password with 4 digits, in the `password` key of `shop-db-password`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-db-password
      type: external-secrets/v1alpha1/password
      properties:
        length: 32
        digits: 4
```
