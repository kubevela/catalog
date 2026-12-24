## Example

Holds the Application's workflow until `staging` has verified the newest Freight, then deploys the smoke tests against it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-checks
  namespace: shop
spec:
  components:
    - name: smoke-tests
      type: webservice
      properties:
        image: ghcr.io/example/shop-smoke:latest
  workflow:
    steps:
      - name: wait-for-staging
        type: kargo/v1alpha1/wait-for-freight
        properties:
          stage: staging
      - name: deploy
        type: deploy
        properties:
          policies: []
```
