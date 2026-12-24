## Example

Soaks a new version of `shop` for 10 minutes after it's applied, and fails the workflow if any monitor tagged
`service:shop` and `env:prod` triggers meanwhile.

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
      - name: deploy
        type: apply-component
        properties:
          component: shop
      - name: soak
        type: datadog/v1alpha1/monitor-gate
        properties:
          monitors:
            tags: ["service:shop", "env:prod"]
          mode: soak
          duration: 10m
```
