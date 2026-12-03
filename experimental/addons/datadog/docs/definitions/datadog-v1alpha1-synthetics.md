## Example

Runs two Synthetic tests against the new version once it's applied, and fails the workflow if a blocking one fails.
The step triggers the tests once per workflow run and waits for their results, up to 20 minutes.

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
  workflow:
    steps:
      - name: deploy
        type: apply-component
        properties:
          component: shop
      - name: e2e
        type: datadog/v1alpha1/synthetics
        properties:
          tests:
            - publicID: abc-def-ghi
            - publicID: jkl-mno-pqr
              startUrl: https://shop.example.com/checkout
          git:
            branch: main
            commitSHA: 9f8e7d6c5b4a39281706f5e4d3c2b1a098765432
```
