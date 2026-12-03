## Example

Deploys whatever image the `prod` Stage has now: when Kargo promotes new Freight into it, the component picks the new image up within a minute (`autoUpdate`), and until the Stage has Freight it deploys `1.4.0`. KubeVela refuses an Application whose required property may be absent, so guard the image with `has()`. Kargo promotes only into a Stage with steps, so give it ones that change nothing, such as `type: steps` with one `compose-output`.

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
      autoUpdate: true
      properties:
        stage: prod
  components:
    - name: shop
      type: webservice
      properties:
        image: '$(has(source.release.images.web.reference) ? source.release.images.web.reference : "ghcr.io/example/shop:1.4.0")'
        port: 8080
```
