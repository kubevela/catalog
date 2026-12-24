A Dapr Resiliency: named timeouts, retries and circuit breakers, and the targets each applies to: apps by id for
service invocation, actor types, and Components, outbound for the app's calls to them and inbound for what they
deliver. A target naming a policy that isn't there, or two policies of a kind with one name, is refused. Without
`scopes`, every app in the namespace takes it. Sidecars read it when they start.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-resiliency
  namespace: shop
spec:
  components:
    - name: shop-resiliency
      type: dapr/v1alpha1/resiliency
      properties:
        timeouts:
          - name: general
            duration: 5s
        retries:
          - name: important
            policy: exponential
            maxInterval: 15s
            maxRetries: 10
        circuitBreakers:
          - name: simple
            trip: consecutiveFailures > 5
            timeout: 30s
        apps:
          - appId: payments
            timeout: general
            retry: important
            circuitBreaker: simple
        components:
          - name: statestore
            outbound:
              retry: important
```
