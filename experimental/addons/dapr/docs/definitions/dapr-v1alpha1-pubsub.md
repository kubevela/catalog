A Dapr pub/sub Component: the broker apps publish to and subscribe through, by the component's name. `type` picks the
broker, without the `pubsub.` prefix, and `metadata` takes its fields, typed from components-contrib's schema, with
every stable and beta broker covered. Credentials, such as `saslPassword`, take only a reference, `{name, key}`, to a
Secret or, with `secretStore`, a secret store. The rest works as the
[state store](/addons/catalog/dapr/definitions/dapr-v1alpha1-state-store)'s does: `secretRefs`, `scopes`, `version`,
`initTimeout` and `ignoreErrors`.

Apps subscribe with the [`subscription`](/addons/catalog/dapr/definitions/dapr-v1alpha1-subscription) trait, naming the
broker in `pubsub`.

## Example

A Kafka broker with SASL, its password from the `kafka-shop` Secret.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-events
  namespace: shop
spec:
  components:
    - name: orders-pubsub
      type: dapr/v1alpha1/pubsub
      properties:
        type: kafka
        metadata:
          brokers: kafka-bootstrap.kafka.svc:9092
          authType: password
          saslUsername: shop
          saslPassword:
            name: kafka-shop
            key: password
          consumerGroup: shop
```
