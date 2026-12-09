## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: assistant
  namespace: ai
spec:
  components:
    - name: phi3-mini
      type: kaito/v1alpha1/model
      properties:
        model: phi-3-mini-128k-instruct
      traits:
        - type: kaito/v1alpha1/adapter
          properties:
            adapters:
              - name: support-tone
                image: registry.example.com/adapters/support-tone:0.1.0
```

The trait applies to a `kaito/v1alpha1/model` or `kaito/v1alpha1/model-set` given by `model`, and refuses one given by `image` or a
tuning job, and refuses a `strength` unless the model has `runtime: transformers`. Its status names the adapters; the model's health is on its component.
