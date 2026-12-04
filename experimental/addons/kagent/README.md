# kagent

Installs [kagent](https://github.com/kagent-dev/kagent), a Kubernetes-native agent platform, with its agents running as [Agent Substrate](../agent-substrate) actors. It depends on the `agent-substrate` addon.

This is an experimental addon. It needs KubeVela v1.12.0-alpha.1 or later.

## What it installs

1. The `kagent` namespace, labelled for Substrate API and database access.
2. kagent's roles, schema and connection Secrets in the shared database from `agent-substrate`.
3. The `kagent-crds` and `kagent` Helm charts from `oci://ghcr.io/kagent-dev/kagent/helm`, with a default `WorkerPool` and the `kagent-default`, `codex-default` and `claude-default` Harnesses.

## Enable

```shell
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

## Parameters

| Name | Default | Description |
| --- | --- | --- |
| `chartRepo`, `chartVersion` | kagent charts, `1.0.1` | Chart source |
| `defaultProvider` | `openAI` | Default model provider |
| `openAIModel` | `gpt-5-mini` | Model for the OpenAI provider |
| `valuesSecret` | `kagent-provider-values` | Secret with extra chart values |
| `workerImage` | `ateworker-gvisor:v1.0.0` | Worker image for the default `WorkerPool` |

## Disabling deletes the data

Disabling this addon removes the `kagent` namespace and its resources. The kagent database schema in `agent-substrate`'s Postgres stays until that addon is disabled, which deletes the whole database.
