## Example

Checks the shop's public URL answers 200 within a second, every five minutes from Dublin and Virginia.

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
        image: registry.example.com/shop:1.4.2
      traits:
        - type: datadog-operator/v1alpha1/uptime-check
          properties:
            url: https://shop.example.com/healthz
            maxResponseTime: 1000
            locations: ["aws:eu-west-1", "aws:us-east-1"]
            message: The shop is down. @slack-shop-alerts
```
