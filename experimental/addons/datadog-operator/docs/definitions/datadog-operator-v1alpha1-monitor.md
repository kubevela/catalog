## Example

Alerts the shop team in Slack when the shop Deployment's CPU stays high, and when it stops reporting.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-cpu
      type: datadog-operator/v1alpha1/monitor
      properties:
        query: avg(last_5m):avg:kubernetes.cpu.usage.total{kube_deployment:shop} > 800000000
        message: CPU on shop is high. @slack-shop-alerts
        tags: ["team:shop"]
        priority: 2
        options:
          thresholds:
            critical: 800000000
            warning: 600000000
          notifyNoData: true
          noDataTimeframe: 10
```
