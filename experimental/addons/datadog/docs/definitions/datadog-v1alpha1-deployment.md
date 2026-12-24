## Example

Records each rollout of `shop` as a DORA deployment, once the component is applied. With an application key in the
Config, a retry in the same workflow run finds the deployment already recorded and leaves it.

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
      - name: record
        type: datadog/v1alpha1/deployment
        properties:
          env: prod
          version: "1.4.2"
          git:
            commitSHA: 9f8e7d6c5b4a39281706f5e4d3c2b1a098765432
            repositoryURL: https://github.com/example/shop
```
