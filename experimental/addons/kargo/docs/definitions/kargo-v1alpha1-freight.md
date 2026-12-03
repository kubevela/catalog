## Example

Deploys whatever image the `prod` Stage has now: when Kargo promotes new Freight into it, the component picks the new image up within a minute. Kargo still promotes into the Stage, so give it a promotion that does nothing, such as `steps` with one `http` call, or none.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: release
      type: kargo/v1alpha1/freight
      properties:
        stage: prod
  components:
    - name: shop
      type: webservice
      properties:
        image: $(source.release.images.web.reference)
        port: 8080
```
