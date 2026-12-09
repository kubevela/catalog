## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: assistant
  namespace: ai
spec:
  components:
    - name: phi4-pool
      type: kaito/v1alpha1/model-set
      properties:
        model: phi-4-mini-instruct
        replicas: 3
        nodeCountLimit: 3
        autoUpgrade:
          strategy: Surge
          schedule: "0 2 * * 6"
          duration: 4h
```

Each replica is a Workspace with its own Service; the status's `selector` selects them. There is no single Service in
front of the replicas: see [Scale out](/addons/catalog/kaito/guide#scale-out).
