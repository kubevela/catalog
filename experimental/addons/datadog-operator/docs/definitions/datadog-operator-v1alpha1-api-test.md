## Example

Checks the payments API's health endpoint every five minutes from two regions, failing on a non-200 or a slow answer.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
  namespace: payments
spec:
  components:
    - name: payments-health
      type: datadog-operator/v1alpha1/api-test
      properties:
        url: https://payments.example.com/v1/health
        assertions:
          - type: statusCode
            operator: is
            target: 200
          - type: responseTime
            operator: lessThan
            target: 500
        locations: ["aws:eu-west-1", "aws:us-east-1"]
        message: The payments API is down. @pagerduty-payments
        tags: ["team:payments"]
```
