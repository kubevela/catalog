## Example

Scales the shop's web tier to zero with no traffic, and back up when a request comes, aiming for 20 concurrent
requests a replica. Callers in the cluster send to `web-proxy` on port 8080.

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
        image: ghcr.io/example/shop-web:1.8
        ports:
          - port: 8000
            expose: true
      traits:
        - type: keda/v1alpha1/http-autoscaler
          properties:
            port: 8000
            concurrency: 20
            maxReplicas: 5
```
