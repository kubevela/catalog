## Example

Watches the shop Deployment for restarts, CrashLoopBackOff and unavailable replicas, and its requests for more than 5% errors or a p99 over half a second, notifying Slack and PagerDuty.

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
        - type: datadog-operator/v1alpha1/monitors
          properties:
            env: prod
            recipients: ["@slack-shop-alerts", "@pagerduty-shop"]
            priority: 2
            tags: ["team:shop"]
            restarts:
              critical: 5
            errorRate:
              enabled: true
              critical: 5
              warning: 2
            latency:
              enabled: true
              critical: 0.5
```
