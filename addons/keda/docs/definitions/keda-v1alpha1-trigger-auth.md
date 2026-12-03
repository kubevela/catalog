## Example

Reads a Prometheus bearer token from a `keda-credentials` Config called `prometheus`, created with
`vela config create prometheus --template=keda-credentials -n shop type=bearer bearerToken=TOKEN`, for a trigger to
name in its `authentication`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-scaling
  namespace: shop
spec:
  components:
    - name: prometheus
      type: keda/v1alpha1/trigger-auth
      properties:
        credentials:
          secret: prometheus
          type: bearer
```
