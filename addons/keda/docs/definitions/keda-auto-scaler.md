`keda-auto-scaler` renders a ScaledObject from KEDA's own trigger spec, as it did in 2.x, with `idleReplicaCount` 0 by
default, so an idle workload scales to zero. New work is better on `keda/v1alpha1/autoscaler`, which checks its
triggers and reports health. VelaUX hides it from its trait picker.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: ghcr.io/example/shop-web:1.8
      traits:
        - type: keda-auto-scaler
          properties:
            minReplicaCount: 1
            maxReplicaCount: 5
            triggers:
              - type: cron
                metadata:
                  timezone: Europe/Dublin
                  start: 0 8 * * 1-5
                  end: 0 20 * * 1-5
                  desiredReplicas: "3"
```
