## Example

Two MCP servers in the cluster behind `/mcp` on the Gateway `ai`: a Kubernetes one, offering its read-only tools alone,
and a docs search server that wants an API key, which the gateway sends it from the Secret `docs-mcp-key`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: tools
  namespace: ai
spec:
  components:
    - name: tools
      type: agent-router/v1alpha1/mcp-route
      properties:
        gateway: ai
        servers:
          - name: kubernetes-mcp
            port: 8080
            tools:
              include: ["pods_list", "pods_log", "events_list"]
          - name: docs-mcp
            port: 3000
            apiKeySecret: docs-mcp-key
```

Clients connect to `http://<gateway address>/mcp` over MCP's Streamable HTTP transport, and see both servers' tools.
