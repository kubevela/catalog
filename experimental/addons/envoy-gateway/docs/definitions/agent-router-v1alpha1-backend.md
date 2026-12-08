## Example

OpenAI, its key read from the Secret `openai-key` in the Application's namespace, and a vLLM server in the cluster that
takes no key. Each is a backend an `agent-router/v1alpha1/ai-route` can send models to.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: backends
  namespace: ai
spec:
  components:
    - name: openai
      type: agent-router/v1alpha1/backend
      properties:
        provider: openai
        credentialsSecret: openai-key
    - name: local
      type: agent-router/v1alpha1/backend
      properties:
        provider: openai-compatible
        host: vllm.models.svc.cluster.local
        port: 8000
```

The Secret holds the key under `apiKey`. Make it by hand, or as a Config from the addon's `agent-router-credentials`
template, which writes the same Secret:

```shell
kubectl -n ai create secret generic openai-key --from-literal=apiKey="$OPENAI_API_KEY"
```

[Credentials](/addons/catalog/envoy-gateway/agent-router#credentials) has the key each provider reads.
