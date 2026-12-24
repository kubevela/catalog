## Example

Holds the shop service to 99.9% of requests without an error, and to a p99 under half a second in 99% of minutes, over 30 days.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop
      type: webservice
      properties:
        image: registry.example.com/shop:1.4.2
      traits:
        - type: datadog-operator/v1alpha1/slos
          properties:
            env: prod
            availability:
              target: 99.9
              warning: 99.95
            latency:
              threshold: 0.5
              target: 99
```
