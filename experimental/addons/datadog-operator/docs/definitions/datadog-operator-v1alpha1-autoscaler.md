## Example

Scales the shop Deployment between 2 and 20 replicas on Datadog's recommendations, holding CPU at 70%.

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
        - type: datadog-operator/v1alpha1/autoscaler
          properties:
            minReplicas: 2
            maxReplicas: 20
            objectives:
              - resource: cpu
                utilization: 70
```
