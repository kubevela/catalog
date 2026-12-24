## Example

Lets the `shop` pods reach Datadog's webhook senders and nothing else from outside the cluster, from the list Datadog
publishes for the EU site. Sources need the `EnableCelExpressions` feature gate, and the Application opts in with the
`app.oam.dev/cel-expressions` annotation.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
  annotations:
    app.oam.dev/cel-expressions: "true"
spec:
  sources:
    - name: datadog
      type: datadog/v1alpha1/ip-ranges
      properties:
        site: datadoghq.eu
  components:
    - name: shop-webhooks
      type: k8s-objects
      properties:
        objects:
          - apiVersion: networking.k8s.io/v1
            kind: NetworkPolicy
            metadata:
              name: shop-datadog-webhooks
            spec:
              podSelector:
                matchLabels:
                  app.oam.dev/component: shop
              policyTypes: ["Ingress"]
              ingress:
                - from: '$(source.datadog.ranges.webhooks.ipv4.map(p, {"ipBlock": {"cidr": p}}))'
```
