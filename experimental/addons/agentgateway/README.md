# agentgateway

[agentgateway](https://agentgateway.dev) is a gateway for AI traffic. It routes requests to LLM providers, MCP tool servers and agents, and applies access rules to them. It is configured through the Kubernetes Gateway API.

This addon installs agentgateway 1.7.0 and a crate of definitions for using it from an Application.

## Before you install

- **KubeVela v1.12.0-alpha.3 or later**, with the `EnableAddonComponent` and `EnableCrateComponent` feature gates on. The definitions ship as a crate, which needs both.
- **The Gateway API CRDs.** The addon does not install them, because other gateways on the cluster share them. Install them once:

  ```shell
  kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.6.3/standard-install.yaml
  ```

  Without them the install stops and names the CRDs that are missing. Nothing else is installed until they exist.

## Install

Install the addon as a component, so its crate is installed with it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: agentgateway
  namespace: vela-system
spec:
  components:
    - name: agentgateway
      type: addon
      properties:
        registry: experimental
        version: 0.1.0
```

`vela addon enable agentgateway` installs the gateway but not the crate, so the definitions below are missing after it.

## Parameters

| Name | Default | Description |
| --- | --- | --- |
| `namespace` | `agentgateway-system` | Namespace the agentgateway controller is installed into |
| `version` | `v1.7.0` | Version of agentgateway, which is also the version of its two Helm charts |
| `values` | | Extra Helm values for the agentgateway controller chart |
| `clusters` | every cluster | Clusters to install agentgateway on |

With `type: addon`, set them under `properties.properties`.

## Definitions

The crate is `agentgateway`, and its API line is `v1alpha1`, the same as agentgateway's own API. Use a definition as `agentgateway/v1alpha1/<name>`.

| Name | Kind | What it gives you |
| --- | --- | --- |
| `gateway` | component | A gateway that listens for AI traffic |
| `mcp-backend` | component | One MCP endpoint on a gateway, in front of one or more MCP servers |
| `mcp-route` | trait | Serves a component that is an MCP server on a gateway |
| `tool-access` | trait | Limits which MCP tools clients can see and call |
| `llm-backend` | component | An LLM provider on a gateway, with its API key kept in a Secret |
| `vela-mcp` | component | KubeVela's own MCP server, running in the cluster |

Each one reports health, and a message that says where it is served or what it is waiting for.

## Try it

A gateway, and an MCP server served on it with two of its tools allowed:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: tools
spec:
  components:
    - name: ai-gateway
      type: agentgateway/v1alpha1/gateway
    - name: everything
      type: webservice
      properties:
        image: node:22-alpine
        cmd: ["npx", "-y", "@modelcontextprotocol/server-everything", "streamableHttp"]
        ports:
          - port: 3001
            expose: true
      traits:
        - type: agentgateway/v1alpha1/mcp-route
          properties:
            gateway:
              name: ai-gateway
            port: 3001
        - type: agentgateway/v1alpha1/tool-access
          properties:
            allow: ["echo", "get-sum"]
```

`vela status tools` shows where it is served:

```text
Served at /mcp/everything on gateway ai-gateway
2 rule(s) in force; tools that match none are hidden
```

Forward the gateway's port and connect an MCP client to `http://localhost:8080/mcp/everything`:

```shell
kubectl port-forward svc/ai-gateway 8080:8080
```

More examples are in [`examples/`](examples): several servers behind one endpoint, an LLM provider, and KubeVela's MCP server.

## KubeVela's MCP server behind the gateway

`vela mcp` speaks MCP over stdio. The `vela-mcp` component runs it in a pod and serves it over HTTP, so agents can reach it through a gateway like any other MCP server:

```yaml
    - name: kubevela
      type: agentgateway/v1alpha1/vela-mcp
      properties:
        serviceAccount: vela-mcp
      traits:
        - type: agentgateway/v1alpha1/mcp-route
          properties:
            gateway:
              name: ai-gateway
            port: 3000
```

The server reads the cluster as the ServiceAccount you name, so that account's RBAC decides what agents can see. The component does not create it. [`examples/vela-mcp.yaml`](examples/vela-mcp.yaml) has a read-only account to start from.

## Good to know

- **Paths.** An endpoint is served at `/mcp/<component name>`, and a provider at `/llm/<component name>`, unless you set `path`. Endpoints on one gateway therefore do not collide.
- **Tool names with several servers.** Clients see each tool as `<server>_<tool>`. A name in `allow` is the tool's own name and allows it on every server. To allow a tool on one server only, use an expression such as `mcp.tool.target == "docs" && mcp.tool.name == "search"`.
- **Self-hosted models.** With `host` set, `llm-backend` sends every request to `apiPath` on that host, `/v1/chat/completions` by default.
- **Removing the addon removes agentgateway's CRDs**, and with them every backend and access rule on the cluster. Applications create theirs again once the addon is back. The Gateway API CRDs are never touched.
- **agentgateway's CRDs are installed by Helm and only watched by KubeVela.** Two of them are too large for KubeVela to apply itself.

## Tests

The definitions have unit tests beside them, and the addon has one at its root. They need no cluster:

```shell
vela def test experimental/addons/agentgateway
```
