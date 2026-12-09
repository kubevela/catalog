## Example

Lets the `prod` Stage of the `shop` Project sync the Argo CD Application `shop-prod`, which the argocd addon's `argocd/v1alpha1/application` writes. Kargo refuses to touch an Argo CD Application without it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-deploy
  namespace: shop
spec:
  components:
    - name: shop-prod
      type: argocd/v1alpha1/application
      properties:
        repoURL: https://gitea.example.com/shop/deploy.git
        path: envs/prod
      traits:
        - type: kargo/v1alpha1/authorized-stage
          properties:
            stage: prod
```
