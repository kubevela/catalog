## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: support-tuning
  namespace: ai
spec:
  components:
    - name: support-tone
      type: kaito/v1alpha1/tuning
      properties:
        model: phi-3-mini-128k-instruct
        instanceType: Standard_NC24ads_A100_v4
        input:
          urls:
            - https://example.com/datasets/support.parquet
        output:
          image:
            name: registry.example.com/adapters/support-tone:0.1.0
            pushSecret: registry-push
```

The component is healthy once the job finishes. Its Workspace, and the GPU node under it, stay until the component is
deleted. Serve the adapter with the [kaito/v1alpha1/adapter](/addons/catalog/kaito/definitions/kaito-v1alpha1-adapter) trait.
