## Example

Registers the shop in the Software Catalog, owned by the shop team, with its runbook and what it depends on.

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
        - type: datadog-operator/v1alpha1/catalog
          properties:
            owner: shop
            tier: "1"
            lifecycle: production
            languages: ["java"]
            links:
              - name: Runbook
                type: runbook
                url: https://wiki.example.com/shop/runbook
            dependsOn: ["service:payments", "datastore:shop-db"]
```
