## Example

Labels `shop` with the owner and tier its Software Catalog entry gives it. Sources need the `EnableCelExpressions`
feature gate, and the Application opts in with the `app.oam.dev/cel-expressions` annotation.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
  annotations:
    app.oam.dev/cel-expressions: "true"
spec:
  sources:
    - name: catalog
      type: datadog/v1alpha1/catalog-entity
      properties:
        name: shop
  components:
    - name: shop
      type: webservice
      properties:
        image: ghcr.io/example/shop:1.4.2
        labels:
          team: '$(source.catalog.owner)'
          tier: '$(source.catalog.tier)'
```
