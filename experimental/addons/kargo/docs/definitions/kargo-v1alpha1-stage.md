## Example

Promotes Freight into `prod` once it has soaked in `staging` for an hour: writes the image into the `shop` Application in the deploy repository, pushes, and has Argo CD sync `shop-prod` to that commit.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-kargo
  namespace: shop
spec:
  components:
    - name: prod
      type: kargo/v1alpha1/stage
      properties:
        requestedFreight:
          - warehouse: shop
            from: stages
            stages: ["staging"]
            soakTime: 1h
        promotion:
          gitops:
            repoURL: https://gitea.example.com/shop/deploy.git
            path: envs/prod/app.yaml
            update: vela-app
            images:
              - repoURL: ghcr.io/example/shop
                component: 0
            argoCDApp: shop-prod
```
