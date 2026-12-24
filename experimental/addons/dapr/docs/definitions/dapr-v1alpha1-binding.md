A Dapr binding Component: an external system that triggers an app (an input binding, Dapr calling the app's route) or
that an app calls out to (an output binding, through its sidecar). `type` picks the binding, without the `bindings.`
prefix, and `metadata` takes its fields, typed from components-contrib's schema for every stable and beta binding.
Credentials take only a reference, `{name, key}`, to a Secret or a secret store; the rest works as the
[state store](/addons/catalog/dapr/definitions/dapr-v1alpha1-state-store)'s does.

## Example

A cron input binding calling the `reports` app's `/nightly` route at two each morning.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: reports
  namespace: shop
spec:
  components:
    - name: nightly
      type: dapr/v1alpha1/binding
      properties:
        type: cron
        metadata:
          schedule: "0 2 * * *"
          route: /nightly
        scopes:
          - reports
```
