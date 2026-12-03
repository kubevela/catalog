## Example

Scales the shop's web tier on CPU, and on the request rate Prometheus reports, between 2 and 20 replicas, and holds
at least 10 through the working day.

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
        cpu: "0.5"
        ports:
          - port: 8000
            expose: true
      traits:
        - type: keda/v1alpha1/autoscaler
          properties:
            minReplicas: 2
            maxReplicas: 20
            triggers:
              - name: cpu
                type: cpu
                value: 70
              - name: requests
                type: prometheus
                serverAddress: http://prometheus-server.o11y-system.svc:9090
                query: sum(rate(http_requests_total{app="web"}[2m]))
                threshold: 50
            schedules:
              - name: office-hours
                start: 0 8 * * 1-5
                end: 0 20 * * 1-5
                timezone: Europe/Dublin
                replicas: 10
```
