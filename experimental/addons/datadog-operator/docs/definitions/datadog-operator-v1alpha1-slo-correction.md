## Example

Leaves the shop SLO's Sunday night maintenance window out of it, two hours each week.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: sunday-maintenance
      type: datadog-operator/v1alpha1/slo-correction
      properties:
        sloID: abc123def456
        category: Scheduled Maintenance
        start: 1796940000
        schedule: recurring
        rrule: FREQ=WEEKLY;INTERVAL=1
        duration: 7200
        timezone: Europe/Dublin
```
