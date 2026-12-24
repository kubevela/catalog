## Example

Tags `shop` for unified service tagging and points its tracer and DogStatsD client at the agent's sockets on the node.
The Datadog Agent must run on each node with its sockets in `/var/run/datadog`, as the datadog-operator addon's
DatadogAgent does by default.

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
      traits:
        - type: datadog/v1alpha1/service
          properties:
            env: prod
            version: "1.4.2"
            logsSource: go
```
