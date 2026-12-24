A Dapr Configuration, which sidecars take by name through the [`sidecar`](/addons/catalog/dapr/definitions/dapr-v1alpha1-sidecar)
trait's `config`. It sets tracing to an OpenTelemetry collector (host and port, no scheme; `secure` for TLS) or a
Zipkin endpoint (its URL), the share of calls traced, metrics, Dapr's preview features by name, and access control:
which apps may invoke the apps taking it, and which of their operations, by path and HTTP verb. Under Advanced,
`httpPipeline` and `appHttpPipeline` run HTTP middleware Components, from the
[`component`](/addons/catalog/dapr/definitions/dapr-v1alpha1-component) definition, on calls into and out of the app.

A policy's `namespace` defaults to the component's. Sidecars read their Configuration when they start, so a change
reaches an app when its pods restart.

## Example

Tracing one call in ten, and only `checkout` allowed to read and write orders.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-config
  namespace: shop
spec:
  components:
    - name: tracing
      type: dapr/v1alpha1/configuration
      properties:
        tracing:
          endpoint: otel-collector.monitoring.svc:4317
          samplingRate: "0.1"
        accessControl:
          defaultAction: deny
          policies:
            - appId: checkout
              operations:
                - name: /orders/*
                  httpVerb: ["GET", "POST"]
                  action: allow
```
