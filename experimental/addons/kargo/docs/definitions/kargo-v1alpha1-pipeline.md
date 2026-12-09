## Example

One Warehouse watching the shop image, and `dev`, `staging` and `prod` taking its Freight in turn, each writing the image into its own environment's Application in Git. `ctx.stage` is the stage a promotion runs in.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-kargo
  namespace: shop
spec:
  components:
    - name: shop
      type: kargo/v1alpha1/pipeline
      properties:
        warehouse:
          subscriptions:
            - name: web
              image:
                repoURL: ghcr.io/example/shop
                constraint: ^1.0.0
        promotion:
          gitops:
            repoURL: https://gitea.example.com/shop/deploy.git
            path: envs/${{ ctx.stage }}/app.yaml
            update: vela-app
            images:
              - repoURL: ghcr.io/example/shop
                component: 0
            argoCDApp: shop-${{ ctx.stage }}
        stages:
          - name: dev
          - name: staging
          - name: prod
            soakTime: 1h
```
