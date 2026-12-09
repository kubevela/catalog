## Example

Makes Freight of each new `1.x` release of the shop image, and of each new commit to the deploy repository's `main` that touches `base/`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-kargo
  namespace: shop
spec:
  components:
    - name: shop
      type: kargo/v1alpha1/warehouse
      properties:
        subscriptions:
          - name: web
            image:
              repoURL: ghcr.io/example/shop
              constraint: ^1.0.0
          - name: config
            git:
              repoURL: https://gitea.example.com/shop/deploy.git
              branch: main
              includePaths: ["base/"]
```
