---
title: kagent
---

The kagent addon installs [kagent](https://kagent.dev), which runs AI agents in the cluster as Kubernetes objects. An
agent names a model, a system prompt and the MCP tools it may call, and kagent runs it as a Deployment that you talk to
in kagent's UI or over [A2A](https://a2a-protocol.org). The addon installs kagent's controller, UI and built-in tool
server, and gives teams definitions to declare the rest beside their applications: [models](#models-and-credentials),
[agents](#your-first-agent), [MCP servers](#mcp-servers), and the [tools each agent is granted](#tools-and-what-an-agent-can-do).
Each definition has its own reference page, linked from the [addon's overview](/addons/catalog/kagent/).

The definitions are the `v1alpha1` API line of the `kagent` crate, so an Application names each one in full, as
`kagent/v1alpha1/agent`, which stays on that line when a later one ships beside it. A bare `agent` is refused, naming
the full type to use; the installed definition is `kagent-v1alpha1-agent`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

:::info
The addon installs kagent 0.10. kagent 1.x is a different product: agents run in sandboxes on Agent Substrate, under a
new API group, and it needs Kubernetes feature gates that managed clusters (EKS, GKE, AKS) can't turn on. The addon
refuses a 1.x `version` until it has definitions for it. It needs KubeVela 1.12 or later and
Kubernetes 1.29 or later.
:::

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

kagent's UI and built-in agents use a default model, and its API key comes from a Secret in kagent's namespace. Create
the Secret first, then enable the addon:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
kubectl create namespace kagent
kubectl -n kagent create secret generic kagent-openai --from-literal=OPENAI_API_KEY="$OPENAI_API_KEY"
vela addon enable kagent
```

This installs two charts from `oci://ghcr.io/kagent-dev/kagent/helm`, both at `0.10.7`, into the `kagent` namespace on
the hub cluster: `kagent-crds`, then `kagent`. The default model is OpenAI's `gpt-4.1-mini`, reading `OPENAI_API_KEY`
from the Secret `kagent-openai`. For another provider, name it and its Secret:

```shell
kubectl -n kagent create secret generic anthropic --from-literal=ANTHROPIC_API_KEY="$ANTHROPIC_API_KEY"
vela addon enable kagent defaultModel.provider=Anthropic defaultModel.model=claude-sonnet-4-5 \
  defaultModel.secret.name=anthropic defaultModel.secret.key=ANTHROPIC_API_KEY
```

To try kagent without a paid key, run a model locally with [Ollama](https://ollama.com). Pick one that can call tools,
such as `llama3.2`:

```shell
ollama pull llama3.2
vela addon enable kagent defaultModel.provider=Ollama defaultModel.model=llama3.2 \
  defaultModel.ollamaHost=http://host.k3d.internal:11434
```

(`host.k3d.internal` is how a k3d cluster reaches the machine it runs on; use your Ollama server's address otherwise.)
Check it is running:

```shell
vela status addon-kagent -n vela-system
kubectl -n kagent get modelconfig default-model-config
```

Then open kagent's UI. It isn't exposed outside the cluster (see [Who can reach kagent](#who-can-reach-kagent)):

```shell
kubectl -n kagent port-forward svc/kagent-ui 8080:8080
```

and browse to `http://localhost:8080`.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kagent/parameters) page.

A parameter left unset sends nothing to the chart, so the chart's own default applies, except where the addon
deliberately differs from upstream: no built-in agents unless named, and a read-only tool server. For a chart setting
with no parameter, the hidden `values` parameter passes [chart values](https://github.com/kagent-dev/kagent/blob/v0.10.7/helm/kagent/values.yaml)
as they are, and overrides what the parameters set. kagent installs two charts, so `values` is keyed by chart name:

```shell
vela addon enable kagent values.kagent.controller.loglevel=debug
```

Nothing checks them, so use it at your own risk. The chart values that take a credential as plain text are refused,
since they would sit in the addon's Application and the Helm release: `providers.<provider>.apiKey`,
`providers.azureOpenAI.config.azureAdToken`, `database.postgres.url`, `grafana-mcp.grafana.serviceAccountToken`,
`oauth2-proxy.config.clientSecret` and `cookieSecret`, and `kagent-tools.tools.prometheus.password` and
`grafana.apiKey`. Each has a Secret-backed way in, named in the refusal.

### Chart version

`version` is the version of both charts, which kagent releases together. The charts are in an OCI registry, which the
`vela` installer pulls by exact version, so with it `version` is exact. With `installWith=flux` or `argo` it can be a
range within one 0.x minor, such as `~0.10.7`, which takes the newest chart in it each time the addon's Application
reconciles, and so upgrades kagent without an addon upgrade. kagent is still at 0.x, where a new minor can change what
the addon sets, so a range that reaches the next minor (`>=0.10 <1`, `^0`) is refused: moving to a new minor is a new
`version`, set with `vela addon upgrade`.

### Installing with Flux or Argo CD

By default the charts install with KubeVela's built-in `helmchart` component. If your platform runs its charts through
Flux or Argo CD, the addon can hand kagent to them instead:

```shell
vela addon enable kagent installWith=flux
```

With Flux, the addon creates an OCI `HelmRepository` and a `HelmRelease` per chart in `vela-system`, the `kagent` one
waiting for `kagent-crds`; it needs Flux 2.3 or later. With Argo CD, it creates an `Application` per chart in the
`argocd` namespace, the `kagent` one retrying until the CRDs exist; it needs Argo CD 3.1 or later, which reads each
chart straight from the OCI registry. Choosing `flux` makes the addon depend on the fluxcd addon 4.0.0 or later, and
`argo` on the argocd addon 1.0.0 or later (both in the experimental registry for now), which `vela addon enable`
installs first if they are missing. An older one already enabled is refused: upgrade it first.

### Clusters

The addon installs kagent on the hub alone, since every cluster needs its own model Secret. Name clusters to install it
on each of them too, after creating the Secret on each:

```shell
vela addon enable kagent clusters='{local,edge-1}'
```

Already running kagent, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already running
kagent?](/addons/catalog/kagent/already-running) has what the addon does with it, what it refuses, and how to hand it
over.

## Your first agent

A team brings its own model key, in its own namespace, and declares a model, an MCP server and an agent in one
Application:

```shell
kubectl create namespace team-a
kubectl -n team-a create secret generic openai --from-literal=OPENAI_API_KEY="$OPENAI_API_KEY"
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: triage-assistant
  namespace: team-a
spec:
  components:
    - name: gpt
      type: kagent/v1alpha1/model
      properties:
        provider: OpenAI
        model: gpt-4.1-mini
        apiKeySecret:
          name: openai
          key: OPENAI_API_KEY
    - name: everything
      type: kagent/v1alpha1/mcp-server
      properties:
        image: node:22-alpine
        command: npx
        args: ["-y", "@modelcontextprotocol/server-everything"]
    - name: triage
      type: kagent/v1alpha1/agent
      properties:
        model: gpt
        description: Answers questions about team-a's workloads
        systemPrompt: |
          You help team-a's on-call engineer. Look before you answer, and keep it short.
      traits:
        - type: kagent/v1alpha1/tool-access
          properties:
            mcpServers:
              - name: everything
                kind: MCPServer
                tools: [echo, get-sum]
        - type: kagent/v1alpha1/agent-runtime
          properties:
            resources:
              limits:
                memory: 512Mi
```

`vela status triage-assistant -n team-a` shows each component's health: the model `Accepted: OpenAI gpt-4.1-mini`, the
MCP server `Ready` once kmcp has it running, and the agent `Ready` once its Deployment is. The agent's details give its
A2A path, `/api/a2a/team-a/triage`.

Talk to it in kagent's UI, where it's listed with kagent's own agents, or over A2A through the controller, at
`http://localhost:8083/api/a2a/team-a/triage/` once it's forwarded:

```shell
kubectl -n kagent port-forward svc/kagent-controller 8083:8083
```

The model sits in the agent's namespace because kagent 0.10 reads an agent's model, and the model's Secret, from the
agent's own namespace. kagent's `default-model-config` is in kagent's namespace, so it serves the UI and the built-in
agents alone.

## Tools, and what an agent can do

An agent pod gets no Kubernetes permissions of its own: kagent makes a ServiceAccount for each agent and binds nothing
to it. What an agent can do is what the tool servers it's granted can do, so the addon keeps both of those explicit.

**The built-in tool server is read-only.** kagent's tool server, `kagent-tools`, gives agents Kubernetes, Helm, Istio,
Argo, Cilium and Prometheus tools. Upstream runs it with every verb on every resource, and with a `shell` tool that runs
any command in its pod. The addon runs it with a read-only ClusterRole that can't read Secrets, and without the shell
and write tools. Turn Secrets on with `toolServer.readSecrets=true`. The upstream server is `toolServer.access=admin`,
asked for by name, and `toolServer.access=off` runs none. `toolServer.groups` narrows what it offers, such as
`toolServer.groups='{k8s,helm}'`.

**Teams get the tool server only when it's shared.** kagent's own `kagent-tool-server` is for agents in kagent's
namespace alone. `toolServer.shareWith` adds a second one, `kagent-shared-tool-server`, for namespaces carrying a label,
or for every namespace with `from: All`. The label key has a dot and a slash in it, so on the command line escape the
dot:

```shell
vela addon enable kagent 'toolServer.shareWith.namespaceLabels.kagent\.dev/tools=shared'
kubectl label namespace team-a kagent.dev/tools=shared
```

**Every tool is named.** The [`kagent/v1alpha1/tool-access`](/addons/catalog/kagent/definitions/kagent-v1alpha1-tool-access) trait grants
an agent its tools, server by server, with each tool it may call named: there is no way to grant a whole server.
`requireApproval` lists the tools a person must approve in kagent's UI before each call. A team using the shared
server writes, in its agent's traits:

```yaml
- type: kagent/v1alpha1/tool-access
  properties:
    mcpServers:
      - name: kagent-shared-tool-server
        namespace: kagent
        tools: [k8s_get_resources, k8s_get_events, k8s_get_pod_logs]
        requireApproval: [k8s_get_pod_logs]
```

**Read access is still a way out.** An agent that can read pod logs and fetch a URL can be talked into sending one to
the other, by text it reads in a log, an issue or a web page. Grant the fewest tools an agent needs, keep tools that
reach outside the cluster away from agents that read sensitive data, and put a NetworkPolicy on the agent's namespace
that allows the model provider and the tool servers and nothing else.

**Who may grant what is a platform decision.** The tool grant is a trait, and an agent's identity is the
[`kagent/v1alpha1/agent-runtime`](/addons/catalog/kagent/definitions/kagent-v1alpha1-agent-runtime) trait, so each can be restricted on
its own. With KubeVela's [definition restrictions](/docs/next/platform-engineers/auth/definition-restrictions),
a platform can let teams create `kagent/v1alpha1/agent` and `kagent/v1alpha1/model` while keeping `kagent/v1alpha1/tool-access` with the shared
server, `kagent/v1alpha1/agent-runtime` and `kagent/v1alpha1/mcp-server` (which runs any image) to itself.

### Who can reach kagent

kagent 0.10 trusts whoever calls it: its controller takes the user from a request header, and every agent's A2A
endpoint is on the controller's port. The addon keeps kagent's Services inside the cluster and offers no ingress, so
reach the UI and A2A with `kubectl port-forward` as above. Fronting kagent with oauth2-proxy is a chart setting the
addon doesn't make yet; it stays in `values` (`values.kagent.oauth2-proxy`, with its secrets in a Secret named in
`oauth2-proxy.config.existingSecret`).

## Built-in agents

kagent ships ten agents (`k8s`, `kgateway`, `istio`, `promql`, `observability`, `argo-rollouts`, `helm`,
`cilium-policy`, `cilium-manager`, `cilium-debug`), each an Agent in kagent's namespace on the default model. Upstream
runs them all; the addon runs those named:

```shell
vela addon enable kagent 'builtinAgents={k8s}'
```

Each one's tool list names write tools too, such as `k8s_patch_resource`, which the read-only tool server doesn't
offer, so a built-in agent on it can look but not change. `observability` brings the Grafana MCP server with it, and
needs a Grafana and a Prometheus to be any use; so do the Istio, Cilium, Argo Rollouts and kgateway agents need their
tools in the cluster. The addon doesn't install any of those.

## Models and credentials

Each team's agents use a [`kagent/v1alpha1/model`](/addons/catalog/kagent/definitions/kagent-v1alpha1-model) in their own namespace,
reading the key from a Secret the team creates there. No parameter or property takes a key itself. The model's page
lists the Secret each provider reads.

Models that need no key: Ollama, and on a cloud, Bedrock and Vertex AI with the agent pod's own cloud identity. Give the
agent that identity with the `kagent/v1alpha1/agent-runtime` trait, as an existing ServiceAccount or annotations for the one
kagent makes:

```yaml
- type: kagent/v1alpha1/agent-runtime
  properties:
    serviceAccount:
      annotations:
        eks.amazonaws.com/role-arn: arn:aws:iam::123456789012:role/triage-bedrock
```

## MCP servers

Two components give agents tools of their own:

- [`kagent/v1alpha1/mcp-server`](/addons/catalog/kagent/definitions/kagent-v1alpha1-mcp-server) runs an MCP server in the cluster from an
  image, with kmcp. A server that speaks MCP over its standard input and output, as most `npx` servers do, is bridged
  to HTTP for agents to reach.
- [`kagent/v1alpha1/remote-mcp-server`](/addons/catalog/kagent/definitions/kagent-v1alpha1-remote-mcp-server) names one running anywhere,
  by URL, with any headers it needs read from Secrets or ConfigMaps.

Once kagent has listed a server's tools, its status shows them:

```shell
kubectl -n team-a get remotemcpserver github -o jsonpath='{.status.discoveredTools[*].name}'
```

An MCP server is a workload like any other, and `kagent/v1alpha1/mcp-server` runs whatever image it's given: an `npx` server
pulls its code from npm each time it starts. Treat it as you would a Deployment.

## Database

kagent keeps sessions in PostgreSQL. By default the chart runs one in kagent's namespace, on a `500Mi` volume. It is for
trying kagent: its password is fixed, `kagent`, and it has no TLS. In production, give kagent a database of your own,
with its connection URL in a Secret in kagent's namespace:

```shell
kubectl -n kagent create secret generic kagent-db \
  --from-literal=url='postgres://kagent:<password>@db.example.com:5432/kagent?sslmode=require'
vela addon enable kagent database.external.secretName=kagent-db
```

The controller reads the URL from the Secret, mounted as a file, so it never passes through the addon. Agent memory,
`memory=true`, stores vectors and needs the [pgvector](https://github.com/pgvector/pgvector) extension in that database;
the bundled one has none, so memory needs `database.external`.

## Limitations

- **Prometheus and Grafana are yours to install.** The `observability` agent needs them, and the addon doesn't install
  them for it.
- **One grant and one runtime per agent.** KubeVela lets a component carry two traits of one type, and kagent's tool
  list is one list, so `kagent/v1alpha1/tool-access` refuses an agent that already has tools from another, and
  `kagent/v1alpha1/agent-runtime` the same. Put every grant in one trait.
- **A trait can't see the agent.** A trait's status sees only what the trait makes, so `kagent/v1alpha1/tool-access` reports what
  it granted, not whether kagent accepted it. A grant kagent refuses, such as a server not shared with the namespace,
  shows on the agent's own health.
- **Exact versions on the `vela` installer.** The charts are in an OCI registry, which `helmchart` pulls by exact
  version: a range needs `installWith=flux` or `argo`.
- **kagent 0.10 only.** See the note at the top of this page.
- **VelaUX cannot add these definitions to an application yet.** It lists them by their installed names, such as
  `kagent-v1alpha1-agent`, and writes that name as the type, which KubeVela refuses for a crate's definition. Write the
  Application in YAML, with the full `kagent/v1alpha1/agent` type, until VelaUX knows crates.

## Uninstall

```shell
vela addon disable kagent
```

kagent's CRDs stay, and with them every Agent, ModelConfig and MCP server teams declared, unless `keepCRDs` was
`false`; with Flux and Argo CD too, the CRDs chart's release leaves them behind. kagent's controller is gone, so those
agents stop running. To remove the CRDs afterwards, delete the Applications that use them first, then:

```shell
kubectl get crd -o name | grep -E 'kagent\.dev$' | xargs kubectl delete
```
