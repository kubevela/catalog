Gives a Deployment's or StatefulSet's pods a Dapr sidecar, by the annotations Dapr's injector reads. `appId` is the
name other apps invoke this one by and Components are scoped to, the component's name by default. `appPort` is where
Dapr reaches the app, for service invocation, pub/sub deliveries and input bindings; leave it out for an app that only
calls out. `config` names a Dapr Configuration, such as one from the
[`configuration`](/addons/catalog/dapr/definitions/dapr-v1alpha1-configuration) component, for tracing, metrics and
access control.

The sidecar's logging, metrics, body size limit, concurrency, app health check, shutdown grace and resources are under
Advanced. `apiTokenSecret` names a Secret whose `token` key apps must send to the sidecar's API; the token itself never
passes through the Application.

The annotations are on the pod template, so pods restart to take the sidecar or a change to it. A sidecar that can't
start shows in the component's own health, as pods that aren't ready.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: nodeapp
  namespace: shop
spec:
  components:
    - name: nodeapp
      type: webservice
      properties:
        image: ghcr.io/dapr/samples/hello-k8s-node:latest
        ports:
          - port: 3000
      traits:
        - type: dapr/v1alpha1/sidecar
          properties:
            appPort: 3000
            config: tracing
            resources:
              requests:
                cpu: 100m
                memory: 64Mi
```
