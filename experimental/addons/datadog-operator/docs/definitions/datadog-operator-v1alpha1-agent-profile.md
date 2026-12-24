## Example

Gives the agents on the GPU node pool more memory than the rest; profiles live in the DatadogAgent's namespace, `datadog`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: datadog-profiles
  namespace: datadog
spec:
  components:
    - name: gpu-nodes
      type: datadog-operator/v1alpha1/agent-profile
      properties:
        nodes:
          - key: pool
            operator: In
            values: ["gpu"]
        config:
          override:
            nodeAgent:
              containers:
                agent:
                  resources:
                    limits:
                      memory: 1Gi
```
