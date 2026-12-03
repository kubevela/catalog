## Example

The orders queue's depth, which an HPA in the shop namespace reads as the external metric `datadogmetric@shop:orders-queue`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: orders-queue
      type: datadog-operator/v1alpha1/metric
      properties:
        query: avg:rabbitmq.queue.messages{queue:orders}
        timeWindow: 5m
```
