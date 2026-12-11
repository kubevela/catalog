## Example

Holds checkout to 99.9% of requests without an error over 30 days, warning below 99.95%.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-availability
      type: datadog-operator/v1alpha1/slo
      properties:
        query:
          numerator: sum:trace.http.request.hits{service:shop}.as_count() - sum:trace.http.request.errors{service:shop}.as_count()
          denominator: sum:trace.http.request.hits{service:shop}.as_count()
        targetThreshold: 99.9
        warningThreshold: 99.95
        tags: ["team:shop"]
```
