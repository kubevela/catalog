## Example

Sends every monitor tagged `team:shop` in prod to the shop team's Slack channel and on-call rotation.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-alerts
      type: datadog-operator/v1alpha1/notification-rule
      properties:
        tags: ["team:shop", "env:prod"]
        recipients: ["slack-shop-alerts", "pagerduty-shop"]
```
