# agentgateway

[agentgateway](https://agentgateway.dev) is a gateway for AI traffic. It sits between your agents and the things they call: MCP tool servers, LLM providers and other agents. It is configured through the Kubernetes Gateway API.

This addon installs agentgateway 1.7.0 and a crate of definitions, so you can run and control all of that from a KubeVela Application.

## Why you would want it

Without a gateway, every agent and every app talks to tools and models directly. That causes the same problems on every team:

| Problem | What the gateway does about it |
| --- | --- |
| Each agent is configured with a different list of MCP server addresses | One address. Every MCP server is a path on it |
| An MCP server exposes twenty tools, and an agent should use three | Hides the rest, and refuses calls to them |
| Every app holds its own copy of the model provider's API key | The key lives in one Secret. Apps call the gateway and never see it |
| Nobody knows, or limits, how many tokens are being spent | Caps tokens or requests per period, for everyone or per caller |
| Prompts carry data that must not leave the company | Refuses prompts that match a pattern or contain personal data |
| Nobody can say which tool or model was called, by whom | One place that logs and traces every call |

## What you get

| Definition | Kind | In one line |
| --- | --- | --- |
| [`gateway`](#gateway) | component | The entry point agents and apps talk to |
| [`mcp-route`](#mcp-route) | trait | Puts an MCP server you run on a gateway |
| [`mcp-backend`](#mcp-backend) | component | One endpoint in front of MCP servers that already exist, inside or outside the cluster |
| [`tool-access`](#tool-access) | trait | Chooses which MCP tools are visible |
| [`llm-backend`](#llm-backend) | component | An LLM provider on a gateway, with its key kept in a Secret |
| [`usage-limit`](#usage-limit) | trait | Caps tokens or requests to a model per period: the cost control |
| [`prompt-guard`](#prompt-guard) | trait | Refuses or masks sensitive content going to and from a model |
| [`vela-mcp`](#vela-mcp) | component | KubeVela's own MCP server, so agents can inspect Applications |

Everything except `vela-mcp` is generic: it works with any MCP server and any supported provider.

**Contents**

- [Before you install](#before-you-install) and [Install](#install)
- [How the pieces fit](#how-the-pieces-fit)
- [Golden paths](#golden-paths)
- [The levers](#the-levers)
- [Reference](#reference), one section per definition
- [Connecting a client](#connecting-a-client)
- [Checking that it works](#checking-that-it-works)
- [Good to know](#good-to-know) and [Not covered yet](#not-covered-yet)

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

### Addon parameters

| Name | Default | Description |
| --- | --- | --- |
| `namespace` | `agentgateway-system` | Namespace the agentgateway controller is installed into |
| `version` | `v1.7.0` | Version of agentgateway, which is also the version of its two Helm charts |
| `values` | | Extra Helm values for the agentgateway controller chart |
| `clusters` | every cluster | Clusters to install agentgateway on |

With `type: addon`, set them under `properties.properties`.

## How the pieces fit

```mermaid
flowchart LR
    C["Agent, IDE or app"] --> G["gateway"]
    G -- "/mcp/<name>" --> M["mcp-route or mcp-backend"]
    G -- "/llm/<name>" --> L["llm-backend"]
    M --> S1["Your MCP servers"]
    M --> S2["vela-mcp"]
    L --> P["LLM provider"]
    T["tool-access"] -. "hides tools" .-> M
    U["usage-limit"] -. "caps tokens" .-> L
    PG["prompt-guard"] -. "checks content" .-> L
```

- A **gateway** is the one address clients talk to.
- An **MCP endpoint** on it is made by `mcp-route` or `mcp-backend`.
- A **model endpoint** on it is made by `llm-backend`.
- The **traits** are the controls. You add them to an endpoint.

The crate is `agentgateway`, and its API line is `v1alpha1`, the same as agentgateway's own API. Use a definition as `agentgateway/v1alpha1/<name>`.

## Golden paths

Each path is the short, supported way to do one common job. They build on each other: path 1 is done once by the platform team, and the rest are done by application teams.

### 1. Platform team: one shared gateway

Do this once per cluster, or once per environment. `allowRoutesFrom: All` lets every namespace attach endpoints to it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ai-gateway
  namespace: platform
spec:
  components:
    - name: ai-gateway
      type: agentgateway/v1alpha1/gateway
      properties:
        allowRoutesFrom: All
```

Teams then refer to it as `gateway: {name: ai-gateway, namespace: platform}`. A team that wants its own gateway adds the same component to its own Application and leaves `allowRoutesFrom` at its default.

### 2. You run an MCP server: put it on the gateway

Your server is a normal component. Two traits put it on the gateway and choose its tools.

```yaml
components:
  - name: docs-search
    type: webservice
    properties:
      image: acme/docs-mcp:1.4
      ports:
        - port: 8080
          expose: true
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway: {name: ai-gateway, namespace: platform}
          port: 8080
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["search", "get_page"]
```

Agents connect to `/mcp/docs-search` on the gateway. The server ships, scales and rolls back with the rest of your Application.

### 3. The MCP server already exists: front it

Use `mcp-backend` when you do not deploy the server yourself. It covers three cases.

**A Service already in the cluster:**

```yaml
  - name: tickets
    type: agentgateway/v1alpha1/mcp-backend
    properties:
      gateway: {name: ai-gateway, namespace: platform}
      servers:
        - name: tickets
          service: tickets-mcp
          port: 8080
```

**A server hosted outside the cluster**, such as a vendor's:

```yaml
      servers:
        - name: issues
          host: mcp.issues.example.com
          port: 443
```

**Several servers behind one address**, so an agent is configured once and sees every tool:

```yaml
  - name: tools
    type: agentgateway/v1alpha1/mcp-backend
    properties:
      gateway: {name: ai-gateway, namespace: platform}
      servers:
        - {name: docs, service: docs-search, port: 8080}
        - {name: tickets, service: tickets-mcp, port: 8080}
        - {name: issues, host: mcp.issues.example.com, port: 443}
    traits:
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["search"]
          expressions:
            - 'mcp.tool.target == "issues" && mcp.tool.name == "create"'
```

Agents connect to `/mcp/tools` and see each tool as `<server>_<tool>`.

### 4. A model for your apps: key in one place, spend capped, prompts checked

Create the Secret once. The key must be under `Authorization`:

```shell
kubectl create secret generic openai-key --from-literal=Authorization=<your key>
```

```yaml
components:
  - name: openai
    type: agentgateway/v1alpha1/llm-backend
    properties:
      gateway: {name: ai-gateway, namespace: platform}
      provider: openai
      apiKeySecret: openai-key
    traits:
      - type: agentgateway/v1alpha1/usage-limit
        properties:
          tokens: 200000
          per: Hours
      - type: agentgateway/v1alpha1/prompt-guard
        properties:
          refusePersonalData: ["CreditCard", "Ssn"]
          refuse: ["(?i)project-atlas"]
```

Apps send OpenAI chat requests to `/llm/openai` on the gateway. They hold no key, they cannot spend past the cap, and guarded prompts never reach the provider.

For a model you host yourself, set `host` and `port` in place of `apiKeySecret`; see [llm-backend](#llm-backend).

### 5. Let agents inspect KubeVela itself

`vela-mcp` runs KubeVela's own MCP server. Add the same two traits as any other MCP server, and allow only the tools that read:

```yaml
components:
  - name: kubevela
    type: agentgateway/v1alpha1/vela-mcp
    properties:
      serviceAccount: vela-mcp
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway: {name: ai-gateway, namespace: platform}
          port: 3000
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["list_applications", "get_application", "explain_application", "diagnose_application"]
```

An agent can then ask "why is the orders app unhealthy?" and get KubeVela's own answer.

## The levers

What you can control, and where.

| You want to | Use | Set |
| --- | --- | --- |
| **Cap what a model costs** | `usage-limit` on an `llm-backend` | `tokens` and `per` |
| Give each team or user its own cap | `usage-limit` | `perCaller`, such as `jwt.sub` or `request.headers["x-team"]` |
| Cap how many calls a model gets | `usage-limit` on an `llm-backend` | `requests`, `burst` and `per` |
| Make every app use a cheaper model | `llm-backend` | `model`, which overrides what the client asks for |
| Keep provider keys out of apps | `llm-backend` | `apiKeySecret` |
| Use your own hosted model | `llm-backend` | `host`, `port`, `apiPath` |
| Choose which tools an agent sees | `tool-access` | `allow` |
| Different tools for different servers or users | `tool-access` | `expressions` |
| Keep sensitive data out of prompts | `prompt-guard` | `refuse`, `refusePersonalData` |
| Mask personal data in replies | `prompt-guard` | `maskInReplies` |
| Share one gateway, or give a team its own | `gateway` | `allowRoutesFrom` |
| Serve HTTPS | `gateway` | `tlsSecret` |

**How the token cap behaves.** The gateway learns how many tokens a call used only when the reply comes back. So the call that crosses the cap is served, and the calls after it are refused with `429` until the period ends. Treat the cap as a ceiling you will slightly overshoot, not an exact budget.

**What is not a lever here.** Budgets in money, per-model price tracking and virtual keys are agentgateway features that these definitions do not expose yet. See [Not covered yet](#not-covered-yet).

## Reference

Each definition reports health, and `vela status` shows a message that says where it is served or what it is waiting for.


### gateway

**What it is for.** The entry point. It starts an agentgateway proxy and listens on one port. Create one per team, or one shared by everyone.

```yaml
components:
  - name: ai-gateway
    type: agentgateway/v1alpha1/gateway
    properties:
      allowRoutesFrom: All
```

| Parameter | Default | Description |
| --- | --- | --- |
| `port` | `8080` | Port the gateway listens on |
| `tlsSecret` | | Name of a TLS Secret in the application's namespace. With it the listener serves HTTPS; without it, HTTP |
| `allowRoutesFrom` | `Same` | Which namespaces may attach endpoints: `Same` for only the application's namespace, `All` for every namespace |
| `gatewayClassName` | `agentgateway` | GatewayClass to use |

**Status.** `Listening on <address>:<port>` once the proxy is programmed.

**Shared gateway.** Set `allowRoutesFrom: All`. Other applications then name it with `gateway: {name: ai-gateway, namespace: <its namespace>}`.

### mcp-route

**What it is for.** You run an MCP server as a component, and want agents to reach it through a gateway. This trait does that. The component needs a Service; with `webservice`, set `expose: true` on the port.

```yaml
components:
  - name: docs-search
    type: webservice
    properties:
      image: acme/docs-mcp:1.4
      ports:
        - port: 8080
          expose: true
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway:
            name: ai-gateway
          port: 8080
```

| Parameter | Default | Description |
| --- | --- | --- |
| `gateway.name` | required | Name of the gateway |
| `gateway.namespace` | the application's | Namespace of the gateway |
| `port` | required | Port of the component's Service that serves MCP |
| `path` | `/mcp/<component name>` | URL path the endpoint is served on |
| `protocol` | `StreamableHTTP` | How the gateway talks to the component: `StreamableHTTP` or `SSE` |
| `service` | the component's name | Name of the component's Service |
| `serverPath` | | URL path of the MCP endpoint on the component, when it is not the protocol's usual one |

**Status.** `Served at /mcp/docs-search on gateway ai-gateway`.

### mcp-backend

**What it is for.** The MCP servers already exist, in the cluster or outside it, and you want one endpoint in front of one or several. With several, clients get all their tools from one URL.

```yaml
components:
  - name: tools
    type: agentgateway/v1alpha1/mcp-backend
    properties:
      gateway:
        name: ai-gateway
      servers:
        - name: docs
          service: docs-search
          port: 8080
        - name: issues
          host: mcp.issues.example.com
          port: 443
```

| Parameter | Default | Description |
| --- | --- | --- |
| `gateway.name` | required | Name of the gateway |
| `gateway.namespace` | the application's | Namespace of the gateway |
| `path` | `/mcp/<component name>` | URL path the endpoint is served on |
| `servers[].name` | required | Name of the server, unique in this backend |
| `servers[].service` | | A Service in the application's namespace that serves MCP. Set this or `host` |
| `servers[].host` | | Host name or IP address of the server. Set this or `service` |
| `servers[].port` | required | Port of the server |
| `servers[].protocol` | `StreamableHTTP` | `StreamableHTTP` or `SSE` |
| `servers[].path` | | URL path of the MCP endpoint on the server, when it is not the usual one |

**Status.** `Served at /mcp/tools on gateway ai-gateway`.

**Tool names.** With more than one server, clients see each tool as `<server>_<tool>`, for example `docs_search` and `issues_create`.

### tool-access

**What it is for.** An MCP server often has more tools than an agent should use. This trait lists the ones clients may see and call. Every other tool is hidden, and calling it is refused.

Add it to a component that has `mcp-route`, or to an `mcp-backend`:

```yaml
    traits:
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["search", "get_page"]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `allow` | `[]` | Names of the tools clients may see and call, as the MCP server names them |
| `expressions` | `[]` | [CEL](https://agentgateway.dev/docs/kubernetes/latest/mcp/tool-access/) expressions for finer rules. A tool is allowed when any expression, or any name in `allow`, matches |
| `backend` | the component's name | Name of the backend to protect, when it is not the one this component created |

**Status.** `2 rule(s) in force; tools that match none are hidden`.

**With several servers.** A name in `allow` is the tool's own name, without the server prefix, and allows it on every server. To allow a tool on one server only, use an expression:

```yaml
          allow: ["search"]
          expressions:
            - 'mcp.tool.target == "issues" && mcp.tool.name == "create"'
```

**By user.** When the gateway signs users in, an expression can use the signed-in user, for example `jwt.sub == "alice" && mcp.tool.name == "create"`. This addon does not set up sign-in; see [Not covered yet](#not-covered-yet).

### llm-backend

**What it is for.** Applications call the gateway with the OpenAI chat API, and the gateway forwards to the provider and adds the API key. Applications never hold the key.

Create the Secret first. The key must be under `Authorization`:

```shell
kubectl create secret generic openai-key --from-literal=Authorization=<your key>
```

```yaml
components:
  - name: openai
    type: agentgateway/v1alpha1/llm-backend
    properties:
      gateway:
        name: ai-gateway
      provider: openai
      apiKeySecret: openai-key
```

| Parameter | Default | Description |
| --- | --- | --- |
| `gateway.name` | required | Name of the gateway |
| `gateway.namespace` | the application's | Namespace of the gateway |
| `provider` | required | `openai`, `anthropic` or `gemini` |
| `path` | `/llm/<component name>` | URL path the provider is served on |
| `model` | | Model to use for every request, whatever the client asks for. The client chooses when not set |
| `apiKeySecret` | | Secret in the application's namespace holding the provider's API key under `Authorization` |
| `host` | | Host of a self-hosted server that speaks the provider's API |
| `port` | | Port to send requests to, used with `host` |
| `apiPath` | `/v1/chat/completions` | URL path of the chat API on `host`, used with `host` |

**Status.** `openai served at /llm/openai on gateway ai-gateway`.

**Call it.** Send a chat request to the endpoint's path:

```shell
curl http://localhost:8080/llm/openai \
  -H 'content-type: application/json' \
  -d '{"model": "gpt-4o-mini", "messages": [{"role": "user", "content": "hello"}]}'
```

**A self-hosted model.** Point `host` and `port` at a server that speaks the OpenAI API, such as vLLM or Ollama. No key is needed unless the server asks for one:

```yaml
      provider: openai
      host: vllm.models.svc.cluster.local
      port: 8000
```

### usage-limit

**What it is for.** Caps how much a model endpoint is used. Cap tokens to control cost, requests to control load, or both.

Add it to an `llm-backend`:

```yaml
    traits:
      - type: agentgateway/v1alpha1/usage-limit
        properties:
          tokens: 200000
          per: Hours
          perCaller: jwt.sub
```

| Parameter | Default | Description |
| --- | --- | --- |
| `tokens` | | LLM tokens allowed in each period. Set this, `requests`, or both |
| `requests` | | Requests allowed in each period |
| `per` | `Minutes` | The period: `Seconds`, `Minutes` or `Hours` |
| `burst` | | Extra requests allowed in a short burst above the `requests` cap |
| `perCaller` | | CEL expression that names the caller, such as `jwt.sub` or `request.headers["x-team"]`. Each caller then gets the caps separately. Everyone shares them when not set |
| `route` | the component's name | Name of the HTTPRoute to limit, when it is not the one this component created |

**Status.** `1 limit(s) in force`.

**What callers see.** `429 rate limit exceeded` until the period ends.

**Model endpoints only.** On an MCP endpoint the limit is accepted but agentgateway 1.7.0 does not enforce it, so this trait is for `llm-backend`.

### prompt-guard

**What it is for.** Checks what goes to a model and what comes back. Use it to keep secrets and personal data from leaving, and to mask personal data in replies.

Add it to an `llm-backend`:

```yaml
    traits:
      - type: agentgateway/v1alpha1/prompt-guard
        properties:
          refuse: ["(?i)project-atlas"]
          refusePersonalData: ["CreditCard", "Ssn"]
          maskInReplies: ["Email"]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `refuse` | `[]` | Regular expressions. A prompt that matches any of them is refused |
| `refusePersonalData` | `[]` | Kinds of personal data. A prompt that contains any of them is refused: `CreditCard`, `Email`, `PhoneNumber`, `Ssn`, `CaSin` |
| `maskInReplies` | `[]` | Kinds of personal data to mask in the provider's replies |
| `message` | `The request was refused by the gateway's prompt guard` | What a refused caller is told |
| `backend` | the component's name | Name of the backend to guard, when it is not the one this component created |

**Status.** `Prompts and replies are being checked`.

**What callers see.** `403` with the message. The prompt is not sent to the provider.

### vela-mcp

**What it is for.** KubeVela has its own MCP server, `vela mcp`, which lets an agent list, explain and diagnose Applications. It speaks MCP over stdio only. This component runs it in a pod and serves it over HTTP, so it can go on a gateway like any other MCP server.

```yaml
components:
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
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["list_applications", "get_application", "explain_application", "diagnose_application"]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `serviceAccount` | required | ServiceAccount the server runs as. The component does not create it |
| `velaVersion` | `v1.12.0-alpha.3` | Version of the vela CLI to run. Use the version of KubeVela on the cluster |
| `namespaces` | every namespace the account can read | Namespaces the server may read Applications, resources and logs from |
| `port` | `3000` | Port the server listens on |
| `velaImage` | `oamdev/vela-cli` | Image that holds the vela CLI |
| `bridgeImage` | `cr.agentgateway.dev/agentgateway:v1.7.0` | Image of the proxy that turns the server's stdio into HTTP |

**Status.** `vela mcp is served by Service kubevela on port 3000`.

**Access.** The server reads the cluster as the ServiceAccount you name, so that account's RBAC decides what agents can see. Give it read access to the kinds your applications create, or the server reports them as unreadable. [`examples/vela-mcp.yaml`](examples/vela-mcp.yaml) has a read-only account to start from.

## Connecting a client

Every endpoint is a URL on the gateway:

| Endpoint | URL |
| --- | --- |
| MCP, from `mcp-route` or `mcp-backend` | `http://<gateway address>:<port>/mcp/<component name>` |
| Model, from `llm-backend` | `http://<gateway address>:<port>/llm/<component name>` |

- **Inside the cluster**, the gateway's address is its Service: `http://ai-gateway.<namespace>:8080`.
- **From your machine**, forward the port:

  ```shell
  kubectl port-forward svc/ai-gateway 8080:8080
  ```

Point any MCP client at the MCP URL with the Streamable HTTP transport. To look around by hand, the MCP Inspector works:

```shell
npx @modelcontextprotocol/inspector
```

## Checking that it works

```shell
vela status <application>
```

shows each component and trait with its message. The common ones:

| Message | Meaning |
| --- | --- |
| `Served at ... on gateway ...` | The endpoint is live |
| `Gateway ... has not accepted the route` | The gateway does not exist, or does not allow routes from this namespace. Set `allowRoutesFrom: All` on it, or fix the name |
| `The agentgateway controller has not accepted the backend` | The backend's settings are invalid. `kubectl describe agentgatewaybackend <name>` says why |
| `The rule is not in force yet`, `The limit is not in force yet`, `The guard is not in force yet` | The endpoint the trait names does not exist, or is not on a gateway |
| `Waiting for the agentgateway controller to start the proxy` | The gateway is new, or the addon is not installed |

## Good to know

- **Paths.** An endpoint is served at `/mcp/<component name>`, and a provider at `/llm/<component name>`, unless you set `path`. Endpoints on one gateway therefore do not collide.
- **Removing the addon removes agentgateway's CRDs**, and with them every backend and access rule on the cluster. Applications create theirs again once the addon is back. The Gateway API CRDs are never touched.
- **agentgateway's CRDs are installed by Helm and only watched by KubeVela.** Two of them are too large for KubeVela to apply itself.

## Not covered yet

agentgateway does more than these definitions expose. For the rest, use its own resources directly, with the `k8s-objects` component:

- **Sign-in for clients**, with JWT, OIDC or API keys.
- **Rate limits on MCP endpoints.** `usage-limit` only takes effect on model endpoints.
- **Agent-to-agent traffic.**
- **Budgets in money, per-model prices and virtual keys.** `usage-limit` caps tokens and requests only.
- **Guardrail services**, such as OpenAI moderation, Bedrock Guardrails and Model Armor. `prompt-guard` covers patterns and built-in personal data kinds.
- **More providers**, such as Bedrock, Vertex AI and Azure.

## Examples

Complete manifests are in [`examples/`](examples):

| File | Shows |
| --- | --- |
| `install.yaml` | Installing the addon |
| `mcp-server.yaml` | A gateway, and an MCP server on it with two tools allowed |
| `mcp-hub.yaml` | One endpoint in front of two MCP servers |
| `llm.yaml` | An LLM provider, with a token cap and a prompt guard |
| `vela-mcp.yaml` | KubeVela's MCP server, with a read-only account |

## Tests

The definitions have unit tests beside them, and the addon has one at its root. They need no cluster:

```shell
vela def test experimental/addons/agentgateway
```
