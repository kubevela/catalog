A platform team publishes Components, and app teams use them by name. Without this source, an app that names a
store nobody made only finds out when its sidecar starts and its first state call fails. With it, the Application
reads the Component before anything deploys, and stops with the reason when the Component is missing, isn't the
building block the app expects (`kind`), or is scoped to other apps (`appId`).

Dapr loads Components from the app's own namespace only, so the source reads the Application's namespace. It gives
the Component's `name`, its `type` (`state.redis`), its `kind` (which of this addon's definitions it is, `component`
for the rest), its `version`, and its `scopes` (empty when every app in the namespace may use it). It reads no
`metadata`, so no host, password or reference passes through it. A read is cached for a minute and never served
stale, so a Component that has gone fails the next deploy. Under KubeVela's authentication, it reads as the
Application's user, who needs `get` on `components.dapr.io` in the namespace.

## Example

The `orders` app takes the platform's `statestore`, checked to be a state store it may use, and passes its name to
the code through `STATE_STORE`. Reading a source needs the Application's `app.oam.dev/cel-expressions` annotation.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: state
      type: dapr/v1alpha1/existing-component
      properties:
        name: statestore
        kind: state-store
        appId: orders
  components:
    - name: orders
      type: webservice
      properties:
        image: ghcr.io/example/orders:1.0.0
        ports:
          - port: 3000
        env:
          - name: STATE_STORE
            value: '$(source.state.name)'
      traits:
        - type: dapr/v1alpha1/sidecar
          properties:
            appPort: 3000
```

With the [state store page's](/addons/catalog/dapr/definitions/dapr-v1alpha1-state-store) `statestore`, scoped to
`orders` and `cart`, this deploys. Set `appId: billing` and the Application stops before deploying, saying the store
is scoped to `orders, cart`.
