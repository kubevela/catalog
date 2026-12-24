A Dapr Component of a kind with no definition of its own: HTTP middleware (`middleware.http.ratelimit`,
`middleware.http.bearer`), the in-memory binary store, and, with `type: other`, any alpha component components-contrib
describes, named in full in `otherType`, such as `lock.redis` or `conversation.openai`. `type` here is the full Dapr
type, prefix and all.

An alpha component's metadata is checked against the same schema as the typed ones: a field it doesn't read, or a
required one left out, is refused, and a credential written inline is refused as everywhere else. What isn't checked is
each field's type, so a value goes to Dapr as written. A stable or beta component through `other` is refused, naming
the definition that types it; name resolution components belong in Dapr's own Configuration and aren't offered.

## Example

A rate limit for HTTP calls to an app, and an alpha distributed lock store. Middleware runs once a
[`configuration`](/addons/catalog/dapr/definitions/dapr-v1alpha1-configuration) names it in `httpPipeline` and the
app's sidecar takes that Configuration.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-extras
  namespace: shop
spec:
  components:
    - name: ratelimit
      type: dapr/v1alpha1/component
      properties:
        type: middleware.http.ratelimit
        metadata:
          maxRequestsPerSecond: 20
    - name: lockstore
      type: dapr/v1alpha1/component
      properties:
        type: other
        otherType: lock.redis
        metadata:
          redisHost: redis-master.shop.svc:6379
          redisPassword:
            name: redis
            key: redis-password
```
