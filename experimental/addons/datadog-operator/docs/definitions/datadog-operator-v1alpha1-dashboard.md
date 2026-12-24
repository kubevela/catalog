## Example

A dashboard of the shop's request rate, for whichever env viewers pick.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-overview
      type: datadog-operator/v1alpha1/dashboard
      properties:
        title: Shop overview
        templateVariables:
          - name: env
            prefix: env
            defaults: ["prod"]
        widgets:
          - definition:
              type: timeseries
              title: Requests
              requests:
                - q: sum:trace.http.request.hits{service:shop,$env}.as_count()
                  display_type: bars
```
