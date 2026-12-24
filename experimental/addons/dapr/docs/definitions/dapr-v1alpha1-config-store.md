A Dapr configuration store Component: where apps read configuration items and subscribe to their changes, through
their sidecars. `type` picks the store, without the `configuration.` prefix, and `metadata` takes its fields, typed
from components-contrib's schema. Credentials take only a reference, `{name, key}`; the rest works as the
[state store](/addons/catalog/dapr/definitions/dapr-v1alpha1-state-store)'s does.

This is Dapr's configuration API for apps. The sidecars' own settings, such as tracing and access control, are a
[`configuration`](/addons/catalog/dapr/definitions/dapr-v1alpha1-configuration).

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-flags
  namespace: shop
spec:
  components:
    - name: flags
      type: dapr/v1alpha1/config-store
      properties:
        type: redis
        metadata:
          redisHost: redis-master.shop.svc:6379
          redisPassword:
            name: redis
            key: redis-password
```
