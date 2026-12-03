## Example

Mutes the monitors tagged `service:shop` while `shop` rolls out, and ends the downtime once it's applied. If the
workflow fails between the two, the downtime still ends by itself after 30 minutes.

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
      - name: mute
        type: datadog/v1alpha1/mute
        outputs:
          - name: downtime
            valueFrom: downtimeID
        properties:
          scope: env:prod AND service:shop
          monitors:
            tags: ["service:shop"]
          duration: 30m
          message: Rolling out shop
      - name: deploy
        type: apply-component
        properties:
          component: shop
      - name: unmute
        type: datadog/v1alpha1/unmute
        inputs:
          - from: downtime
            parameterKey: downtimeID
```
