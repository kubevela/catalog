## Example

Holds the shop's autoscaling while a database migration runs, then lets KEDA scale again.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: ghcr.io/example/shop-web:1.9
      traits:
        - type: keda/v1alpha1/autoscaler
          properties:
            triggers:
              - name: cpu
                type: cpu
                value: 70
  workflow:
    steps:
      - name: hold-scaling
        type: keda/v1alpha1/pause-autoscaling
      - name: deploy
        type: deploy
        properties:
          policies: []
      - name: resume-scaling
        type: keda/v1alpha1/pause-autoscaling
        properties:
          resume: true
```
