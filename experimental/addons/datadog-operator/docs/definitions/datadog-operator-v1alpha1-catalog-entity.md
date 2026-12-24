## Example

Registers the shop's Postgres database in the Software Catalog, as part of the commerce system.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-db
      type: datadog-operator/v1alpha1/catalog-entity
      properties:
        kind: datastore
        owner: shop
        type: postgres
        tier: "1"
        lifecycle: production
        componentOf: ["system:commerce"]
```
