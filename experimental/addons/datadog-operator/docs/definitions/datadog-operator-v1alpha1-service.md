## Example

Tags the shop Deployment as service `shop`, version `1.4.2`, in prod, with its logs through Datadog's Java pipeline. Tracers come from the instrumentation trait.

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
        image: registry.example.com/shop:1.4.2
      traits:
        - type: datadog-operator/v1alpha1/service
          properties:
            env: prod
            version: 1.4.2
            logsSource: java
```
