## Example

Makes the `shop` namespace a Kargo Project, auto-promotes Freight into `dev`, and lets the Gitea repository's pushes wake the Warehouses. The namespace must exist first, labelled `kargo.akuity.io/project: "true"`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-kargo
  namespace: shop
spec:
  components:
    - name: shop
      type: kargo/v1alpha1/project
      properties:
        promotionPolicies:
          - stage: dev
        webhookReceivers:
          - name: gitea
            provider: gitea
            secret: gitea-webhook
```
