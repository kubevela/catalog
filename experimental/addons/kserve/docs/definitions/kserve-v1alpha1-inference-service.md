## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: iris
  namespace: ml-demo
spec:
  components:
    - name: sklearn-iris
      type: kserve/v1alpha1/inference-service
      properties:
        modelFormat: sklearn
        storageUri: gs://kfserving-examples/models/sklearn/1.0/model
        resources:
          requests: {cpu: 100m, memory: 512Mi}
          limits: {cpu: "1", memory: 1Gi}
      traits:
        - type: kserve/v1alpha1/autoscaling
          properties: {minReplicas: 1, maxReplicas: 3, metric: cpu, target: 70}
```

## Status

| Message | When |
| --- | --- |
| `Ready` | KServe reports the model ready |
| `Stopped` | `stop: true`; healthy |
| `Model failed to load: <reason>: <message>` | the model server can't load what `storageUri` points at |
| `PredictorReady: <message>` or `IngressReady: <message>` | the first part that isn't ready yet |
| `Waiting for KServe` | before KServe reports anything |

The details carry `url`, `address` (in the cluster), `deploymentMode`, `runtime`, `modelState`, and on Knative
`latestReadyRevision`.
