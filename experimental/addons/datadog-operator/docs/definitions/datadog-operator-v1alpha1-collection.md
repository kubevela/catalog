## Example

Tags everything the orders API sends with its team, keeps its proxy sidecar's logs out of Datadog, and has its
tracers reach the agent through the node's socket.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-edge
  namespace: shop
spec:
  components:
    - name: orders-edge
      type: webservice
      properties:
        image: registry.example.com/orders-api:2.0.1
        ports:
          - port: 8000
            expose: true
      traits:
        - type: sidecar
          properties:
            name: proxy
            image: envoyproxy/envoy:v1.36.2
        - type: datadog-operator/v1alpha1/collection
          properties:
            tags:
              team: orders
            containers:
              - name: proxy
                logs: false
            configMode: socket
```
