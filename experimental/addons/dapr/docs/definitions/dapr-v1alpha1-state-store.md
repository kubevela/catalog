A Dapr state store: where apps keep key/value state through their sidecars, and where actors keep theirs. `type`
picks the store, `redis` by default, without the `state.` prefix Dapr's own Components carry, and `metadata` takes that store's fields,
typed from components-contrib's schema for Dapr 1.19.3, the addon's default `version`. A field the store doesn't read, a
required one left out, or a value outside a field's choices is refused before anything is applied. Every stable and
beta state store has a type here; an alpha one goes through [`component`](/addons/catalog/dapr/definitions/dapr-v1alpha1-component)
with `type: other`.

A field that holds a credential, such as `redisPassword` or `connectionString`, takes only a reference, `{name, key}`,
to a key of a Secret in the Application's namespace, or of a secret store named in `secretStore`. Written inline it's
refused. Any other field can come by reference too, through `secretRefs`. The Component never holds the value, so
neither does anything KubeVela records about it.

`scopes` names the app ids that may use the store; without it, every app in the namespace can. A store with more than
one version, such as `postgresql`, takes the newest unless `version` says otherwise. Sidecars load Components when they
start, so a new or changed store reaches an app when its pods restart. The component is healthy once the Component
exists, and its status names the type, the version and the apps it's for.

## Example

A Redis store for the `orders` and `cart` apps, its password from the `redis` Secret, and actor state in it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-state
  namespace: shop
spec:
  components:
    - name: statestore
      type: dapr/v1alpha1/state-store
      properties:
        type: redis
        metadata:
          redisHost: redis-master.shop.svc:6379
          redisPassword:
            name: redis
            key: redis-password
          actorStateStore: true
        scopes:
          - orders
          - cart
```

The store's name is the component's, `statestore`, which is what apps pass to Dapr's state API.
