Subscribes the component's app to a topic on a Dapr pub/sub, through a declarative Subscription (`dapr.io/v2alpha1`)
scoped to the app's id. Dapr delivers each message to `route` on the app, or to the first of `rules` whose `match`, a
CEL expression on the CloudEvent, holds. A message the app fails goes to `deadLetterTopic`, when set. `bulkSubscribe`
delivers messages in batches, and `metadata` passes the broker's own subscription settings.

The app needs a sidecar with `appPort`, from the [`sidecar`](/addons/catalog/dapr/definitions/dapr-v1alpha1-sidecar)
trait, and `appId` must match it where the sidecar sets its own. The Subscription is named after the component and the
topic, or `name`. Sidecars read Subscriptions when they start.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: checkout
  namespace: shop
spec:
  components:
    - name: checkout
      type: webservice
      properties:
        image: ghcr.io/example/checkout:1.4
        ports:
          - port: 8080
      traits:
        - type: dapr/v1alpha1/sidecar
          properties:
            appPort: 8080
        - type: dapr/v1alpha1/subscription
          properties:
            pubsub: orders-pubsub
            topic: orders
            route: /orders
            rules:
              - match: event.type == "order.priority"
                path: /orders/priority
            deadLetterTopic: orders-failed
```
