## Example

Mutes the shop team's monitors in staging every weekday night, from 20:00 Dublin time for ten hours.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: staging-nights
      type: datadog-operator/v1alpha1/downtime
      properties:
        scope: env:staging
        monitorTags: ["team:shop"]
        schedule: recurring
        recurrences:
          - rrule: FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR
            duration: 10h
            start: "2026-12-07T20:00:00"
        timezone: Europe/Dublin
```
