## Example

Runs a Job for each upload waiting in a RabbitMQ queue, up to 20 at once, reading the broker's address from a
`keda-credentials` Config called `rabbitmq` through the `rabbitmq` trigger-auth.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: thumbnails
  namespace: shop
spec:
  components:
    - name: rabbitmq
      type: keda/v1alpha1/trigger-auth
      properties:
        credentials:
          secret: rabbitmq
          type: rabbitmq
    - name: thumbnails
      type: keda/v1alpha1/scaled-job
      properties:
        image: ghcr.io/example/thumbnails:1.4
        memory: 512Mi
        maxReplicas: 20
        triggers:
          - name: uploads
            type: rabbitmq
            queueName: uploads
            value: 1
            authentication:
              name: rabbitmq
```
