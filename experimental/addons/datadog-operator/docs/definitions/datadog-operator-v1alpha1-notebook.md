## Example

A runbook for checkout failures: what to check first, beside the shop's error rate over the last four hours.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: checkout-runbook
      type: datadog-operator/v1alpha1/notebook
      properties:
        name: When checkout fails
        type: runbook
        timeSpan: 4h
        cells:
          - markdown: |
              # When checkout fails
              Check the payments API test first, then the error rate below.
          - cell:
              definition:
                type: timeseries
                requests:
                  - q: sum:trace.http.request.errors{service:shop}.as_count()
                    display_type: bars
              graph_size: m
```
