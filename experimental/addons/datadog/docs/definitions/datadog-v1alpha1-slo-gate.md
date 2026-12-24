## Example

Holds a production rollout back while any of the service's SLOs is breached, or has less than 10% of its 30-day error
budget left.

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
        image: ghcr.io/example/shop:1.4.2
  workflow:
    steps:
      - name: slos
        type: datadog/v1alpha1/slo-gate
        properties:
          query: service:shop env:prod
          minErrorBudget: 10
      - name: deploy
        type: apply-component
        properties:
          component: shop
```
