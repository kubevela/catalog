## Example

Tags the shop Deployment as service `shop`, version `1.4.2`, in prod, and has the admission controller inject Datadog's Java tracer.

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
            language: java
            logsSource: java
```
