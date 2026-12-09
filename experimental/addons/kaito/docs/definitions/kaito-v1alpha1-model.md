## Examples

A preset on GPU nodes KAITO provisions:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: assistant
  namespace: ai
spec:
  components:
    - name: phi4-mini
      type: kaito/v1alpha1/model
      properties:
        model: microsoft/Phi-4-mini-instruct
        instanceType: Standard_NC24ads_A100_v4
```

A model server's image, on CPU, on a node labelled `apps=llama`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: llama
  namespace: ai
spec:
  components:
    - name: llama
      type: kaito/v1alpha1/model
      properties:
        image: ghcr.io/kaito-project/aikit/llama3.2:1b
        args: ["run", "--address=:5000"]
        resources:
          requests:
            memory: 3Gi
        nodeSelector:
          apps: llama
```

The model is served at `http://<component>.<namespace>.svc/v1`, which the status shows as `endpoint`. See
[Serve a model](/addons/catalog/kaito/guide#serve-a-model) for gated models, vLLM settings and the status messages.
