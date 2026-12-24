## Example

Opens the shop in Chrome every 15 minutes and checks the cart page loads.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-cart
      type: datadog-operator/v1alpha1/browser-test
      properties:
        url: https://shop.example.com
        locations: ["aws:eu-west-1"]
        steps:
          - name: Open the cart
            type: goToUrl
            value: https://shop.example.com/cart
          - name: The cart shows
            type: assertPageContains
            value: Your cart
        message: The cart page broke. @slack-shop-alerts
```
