## Example

Injects Datadog's Python tracer into the orders API, drops its health-check lines and masks card numbers before its
logs leave the node, joins its stack traces into one log, and scrapes its Prometheus endpoint for two metrics.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
spec:
  components:
    - name: orders-api
      type: webservice
      properties:
        image: registry.example.com/orders-api:2.0.1
        ports:
          - port: 8000
            expose: true
          - port: 9000
            name: metrics
      traits:
        - type: datadog-operator/v1alpha1/instrumentation
          properties:
            apm:
              tracers:
                python: "3"
            logs:
              - source: python
                rules:
                  - type: exclude
                    name: health-checks
                    pattern: GET /healthz
                  - type: mask
                    name: card-numbers
                    pattern: '\b\d{4}[ -]?\d{4}[ -]?\d{4}[ -]?\d{4}\b'
                    replacement: "[card]"
                  - type: multiLine
                    name: stack-traces
                    pattern: '\d{4}-\d{2}-\d{2}'
            openmetrics:
              - port: metrics
                namespace: orders
                metrics:
                  - orders_placed_total
                  - http_request_duration_seconds
```
