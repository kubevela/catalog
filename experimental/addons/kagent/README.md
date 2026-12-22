# kagent

Installs [kagent](https://github.com/kagent-dev/kagent), a Kubernetes-native agent platform, with its agents running as [Agent Substrate](../agent-substrate) actors. It depends on the `agent-substrate` addon.

This is an experimental addon. It needs KubeVela v1.12.0-alpha.1 or later; from v1.12.0-alpha.4 the database setup Jobs also hold back the charts that need them (see agent-substrate's Limitations).

Kubernetes has to meet `agent-substrate`'s requirements: 1.35 or later with the `ClusterTrustBundle`, `ClusterTrustBundleProjection` and `PodCertificateRequest` feature gates, and `certificates.k8s.io/v1beta1` enabled before 1.37 (1.37 serves these APIs as `certificates.k8s.io/v1`).

## What it installs

1. The `kagent` namespace, labelled for Substrate API and database access.
2. kagent's roles, schema and connection Secrets in the shared database from `agent-substrate`.
3. The `kagent-crds` and `kagent` Helm charts from `oci://ghcr.io/kagent-dev/kagent/helm`, with a default `WorkerPool` and the `kagent-default`, `codex-default` and `claude-default` Harnesses.
4. Component and trait definitions for kagent objects (see [Definitions](#definitions)).

## Enable

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable experimental/agent-substrate
vela addon enable experimental/kagent
```

## Model provider key

The key must not be in Git. Put chart values in a Secret in the `vela-system` namespace (KubeVela reads `valuesFrom` sources only from the Application's namespace), managed with External Secrets or Sealed Secrets:

```shell
kubectl create secret generic kagent-provider-values -n vela-system \
  --from-file=values.yaml=provider-values.yaml   # providers.openAI.apiKey: ...
```

The addon reads it through the chart's `valuesFrom`. A changed key is applied when the addon is enabled again.

## Try an agent

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: Agent
metadata:
  name: my-agent
  namespace: kagent
spec:
  harnessRef:
    name: kagent-default
  template:
    inline:
      description: A helpful assistant
      systemPrompt: You are a helpful assistant.
      modelConfig:
        name: default-model-config
```

The Agent is ready when its `Ready` condition is `True`.

The same agent as an Application, with the `kagent-agent` component:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: my-agent
  namespace: kagent
spec:
  components:
    - name: my-agent
      type: kagent-agent
      properties:
        description: A helpful assistant
        systemPrompt: You are a helpful assistant.
        model:
          name: default-model-config
```

[`examples/kagent/coding-agents`](../../../examples/kagent/coding-agents) is a larger example: five coding agents on the `claude` harness, with skills, egress and a model on Bedrock or the Anthropic API.

## Definitions

Each writes one kagent `api.kagent.dev/v1alpha3` object, except `kagent-worker`, which only labels an Agent Substrate `WorkerPool`. Parameters are checked against the kagent 1.1.0 CRDs. `vela show <name>` lists the parameters.

| Name | Kind | Writes | Healthy when |
| --- | --- | --- | --- |
| `kagent-agent` | component | Agent: prompt, model, MCP servers, subagents, skills | `Ready=True` for the current generation |
| `kagent-agent-template` | component | AgentTemplate, for subagents and `kagent-agent`'s `template` | always (no status) |
| `kagent-model` | component | ModelConfig; the API key only as a Secret reference | `Accepted` and `ResolvedRefs` True |
| `kagent-mcp-server` | component | RemoteMCPServer reachable by URL | `Accepted=True` (tools listed) |
| `kagent-harness` | component | Harness (`kagent`, `claude` or `codex`; no bring-your-own image) | always (no status) |
| `kagent-egress` | trait on `kagent-agent` | EgressPolicy `<component>-egress`, added to the Agent's `egressPolicyRefs` | always (no status) |
| `kagent-mcp-endpoint` | trait on `webservice` (the webhook admits any Deployment component, but the URL needs a Service named after the component) | RemoteMCPServer for the component's own Service | `Accepted=True` |
| `kagent-worker` | trait on agent-substrate's `workerpool` | the labels kagent selects workers by, on the WorkerPool | the pool's own health |

An Agent's Harness, AgentTemplates and EgressPolicies, and the Harness's WorkerPool, must be in the Agent's namespace, because kagent resolves those references only there. A ModelConfig or RemoteMCPServer in another namespace works only when its `allowedNamespaces` admits the Agent's namespace. For a ModelConfig with an API key that is not enough on Substrate: the egress gateway resolves the key's Secret for the Agent's atespace, and refuses (HTTP 403, "atespace ... is not permitted to resolve secrets in namespace ...") unless agent-substrate's `credentialNamespaces` grants that namespace, which gives the atespace every Secret there. Give such a namespace its own `kagent-model` and Secret instead. The chart creates its Harnesses, WorkerPool and default ModelConfig only in `kagent`. So an Application in another namespace brings its own `kagent-harness`, a `workerpool` (agent-substrate 0.3.0 or later) with the `kagent-worker` trait, and a `kagent-model`. Without the trait the pool's workers start, but kagent places no agent on them.

The rules the CRDs enforce with CEL (one prompt source, one auth method, provider settings only for the selected provider, and others) are repeated in the definitions, so `vela dry-run` refuses a bad Application and gives the reason, for example `undefined field: "systemPrompt and systemPromptFrom cannot both be set"`. CUE cannot raise an error of its own, so a failed check looks up a field that does not exist, and the field name is the message.

### Tests

```shell
uv run --no-project --with pyyaml python3 tests/run_tests.py [filter]
```

`tests/render/<case>/app.yaml` goes through `vela dry-run --offline` with this addon's definitions, agent-substrate's (for `kagent-worker` on a `workerpool`) and KubeVela's stock `webservice` (for `kagent-mcp-endpoint`). The offline dry-run knows only the definitions it is given, so the runner downloads `webservice` from kubevela's `vela-templates` at the installed vela CLI's version and caches it; the first run needs network. The output has to contain `expected.yaml`, or the run has to fail with each line of `error.txt`. `tests/health/*.yaml` evaluates a definition's `healthPolicy` with `cue` against a status, and its `customStatus` message when the case gives one. The runner is [`hack/addons/definition-tests/definition_tests.py`](../../../hack/addons/definition-tests/definition_tests.py). These tests prove the templates and the CUE-side checks. Admission (the CRDs' own CEL) and the controller are not exercised.

Checked on a cluster on 2026-12-07 (EKS, Kubernetes 1.37, KubeVela 1.12.0-alpha.3, both addons 0.3.0). One Application in `kagent` with all eight definitions reached `running`. Every component's health message matched its `customStatus`: WorkerPool `1/1 workers ready`, ModelConfig `Accepted=True ResolvedRefs=True`, Agent `Ready=True ActorTemplate golden snapshot is ready` (with a `kagent-egress` EgressPolicy), and a `webservice` with `kagent-mcp-endpoint` whose RemoteMCPServer was Accepted with 126 tools discovered. For three error cases (two auth methods, two prompts, memory on a claude harness), the raw CR was also rejected by the CRD's CEL on `kubectl apply --dry-run=server`. For the harness case CEL gives a different message, about setting exactly one of `kagent`, `codex`, `claude` and `byo`. No model call was made; the model key was a placeholder.

Checked again on 2026-12-22 on kind (Kubernetes 1.37.0, KubeVela 1.12.0), after an upgrade from kagent 1.0.1 to this version's defaults, kagent 1.1.0 on Substrate 1.1.0. The addon reached `running`. Every render case passed `vela dry-run` against the cluster, which goes through KubeVela's admission webhook. The objects of every case that should render were accepted by `kubectl apply --dry-run=server` against the 1.1.0 CRDs, after `kagent-model` learned the CRD's rule that only Bedrock and SAPAICore take an `apiKey` without a key. A ModelConfig with an `allowedNamespaces` selector reached `Accepted=True ResolvedRefs=True`, and a `webservice` with `kagent-mcp-endpoint` created its RemoteMCPServer.

## Parameters

| Name | Default | Description |
| --- | --- | --- |
| `chartRepo`, `chartVersion` | kagent charts, `1.1.0` | Chart source. The definitions need kagent 1.1: `kagent-egress` writes the EgressPolicy `rules` field, which 1.0 does not have |
| `defaultProvider` | `openAI` | Default model provider |
| `openAIModel` | `gpt-5-mini` | Model for the OpenAI provider |
| `valuesSecret` | `kagent-provider-values` | Secret with extra chart values |
| `workerImage` | `ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.1.0@sha256:fe6bac980af991c432ea1ce65c6cc20a38e518fb96593fc0bde9117f5e0ca1d0` | Worker image for the default `WorkerPool` |

## Disabling deletes the data

Disabling this addon removes the `kagent` namespace and its resources. The kagent database schema in `agent-substrate`'s Postgres stays until that addon is disabled, which deletes the whole database.
