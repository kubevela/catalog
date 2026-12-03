## Example

Injects Datadog's Python tracer into the orders worker and runs the Redis check against its sidecar.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
spec:
  components:
    - name: orders-worker
      type: webservice
      properties:
        image: registry.example.com/orders-worker:2.0.1
      traits:
        - type: datadog-operator/v1alpha1/instrumentation
          properties:
            apm:
              tracers:
                python: "3"
            checks:
              - integration: redisdb
                container: redis
                instances:
                  - host: "%%host%%"
                    port: 6379
```
