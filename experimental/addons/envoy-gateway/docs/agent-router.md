---
title: Agent Router
---

[Agent Router](https://theagentrouter.ai), formerly Envoy AI Gateway, gives your apps one OpenAI-compatible endpoint for
every model they use, hosted (OpenAI, Anthropic, AWS Bedrock, Azure OpenAI, GCP Vertex AI, Cohere) or running in your
own cluster (vLLM, KServe, llm-d), and one MCP endpoint for the tools of several MCP servers. The providers' credentials
sit on the gateway with the platform team: an app sends a model name, never a key, and the gateway picks the backend,
falls back when one is down, and records the tokens each request used.

It runs on Envoy Gateway, as an extension of it: its controller reworks what Envoy Gateway programs into its proxies,
and an external processor beside each Envoy proxy reads and rewrites the requests. So the envoy-gateway addon installs
it, with `aiGateway`, and configures Envoy Gateway for it in the same step. The project moved to the Agentic AI Foundation
under its new name, and kept everything you deploy: the `aigateway.envoyproxy.io` API group and the charts.

## Turning it on

```shell
vela addon enable envoy-gateway aiGateway=true
```

On top of Envoy Gateway, this:

- installs Agent Router `1.3.0`'s controller, from the project's `ai-gateway-helm` chart in `oci://docker.io/envoyproxy`,
  into the addon's namespace, after Envoy Gateway;
- adds Agent Router's six CRDs, from the same release, to the Job that applies Envoy Gateway's, so they upgrade with
  the addon too;
- turns on Envoy Gateway's Backend API and points its extension manager at Agent Router's controller;
- installs the `v1alpha1` line of the `agent-router` crate: `agent-router/v1alpha1/backend`,
  `agent-router/v1alpha1/ai-route` and `agent-router/v1alpha1/mcp-route`, each with its own reference page, linked
  from the [addon's overview](/addons/catalog/envoy-gateway/).

`aiGatewayVersion` picks the release, exact, at `1.2.0` or later. Agent Router 1.3 needs Envoy Gateway 1.10.0 or later,
and 1.2 needs 1.9.2 or later, so the addon refuses a `version` below that. The CRDs come from the project's repository on
GitHub at that release's tag; where clusters can't reach it, `aiGatewayCRDsURL` names a mirror holding the same layout.

Agent Router's webhook puts the external processor into each Envoy proxy pod as it's created. A Gateway that was running
before `aiGateway` was on has proxies without it, so restart them once:

```shell
kubectl -n envoy-gateway-system rollout restart deployment -l gateway.envoyproxy.io/owning-gateway-name=<gateway>
```

`replicas`, `highAvailability` and the pod settings (`nodeSelector`, `tolerations`, `affinity`, `priorityClassName`,
`imageRegistry`, `imagePullSecrets`) apply to Agent Router's controller as well as Envoy Gateway's. Anything else of
its chart goes through `values`, under `agent-router`, as the chart's
[values](https://github.com/theagentrouter/agent-router/blob/v1.3.0/manifests/charts/ai-gateway-helm/values.yaml) name it.

## Credentials

No definition takes a key. A backend names a Secret in its own namespace, `credentialsSecret`, and the gateway reads the
key from there; the key never passes through an Application, so it never lands in KubeVela's records of what it applied.
Agent Router's controller does copy it, into the configuration it writes for each Gateway's external processor: a
Secret in the addon's namespace, `<gateway>-<gateway namespace>-<hash>` and its `-part-000`, `-part-001` and so on. So
whoever can read Secrets in `envoy-gateway-system` can read every provider key behind every Gateway.
Which key the Secret holds depends on the provider:

| Provider | Secret key |
| --- | --- |
| `openai`, `anthropic`, `cohere`, `azure-openai`, `openai-compatible` | `apiKey` |
| `aws-bedrock`, `aws-anthropic` | `credentials`, an AWS credentials file |
| `gcp-vertex`, `gcp-anthropic` | `service_account.json`, a service account's key file |
| `azure-openai` with `azureIdentity` | `client-secret`, the Entra ID application's |

Make it by hand, or with GitOps, before or after the Application:

```shell
kubectl -n ai create secret generic openai-key --from-literal=apiKey="$OPENAI_API_KEY"
```

Or, once the addon is enabled, write it as a Config from the `agent-router-credentials` template, in VelaUX's Configs or
with the CLI. The Config is the Secret, under the same name:

```shell
vela config create openai-key --template agent-router-credentials --namespace ai type=api-key apiKey="$OPENAI_API_KEY"
```

On AWS, leave `credentialsSecret` out for the Envoy proxies' own identity, IRSA or EKS Pod Identity. That needs the
proxies' ServiceAccount to carry the role, which Envoy Gateway sets through an EnvoyProxy the Gateway names; the
`gateway-api/v1alpha1/gateway` component doesn't write one, so make the Gateway and its EnvoyProxy yourself for
now.

## One endpoint for your models

A Gateway, two backends and a route. Apps ask for `chat`, and the gateway sends three in four requests to OpenAI and one
to Azure OpenAI, both as `gpt-4o-mini`; when neither has a healthy endpoint, it falls back to the Llama model running in
the cluster. `claude-sonnet-4` goes to Anthropic as it is:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: models
  namespace: ai
spec:
  components:
    - name: ai
      type: gateway-api/v1alpha1/gateway
      properties:
        gatewayClassName: envoy-gateway
    - name: openai
      type: agent-router/v1alpha1/backend
      properties:
        provider: openai
        credentialsSecret: openai-key
    - name: azure
      type: agent-router/v1alpha1/backend
      properties:
        provider: azure-openai
        host: shop.openai.azure.com
        credentialsSecret: azure-key
    - name: anthropic
      type: agent-router/v1alpha1/backend
      properties:
        provider: anthropic
        credentialsSecret: anthropic-key
    - name: local
      type: agent-router/v1alpha1/backend
      properties:
        provider: openai-compatible
        host: vllm.models.svc.cluster.local
        port: 8000
    - name: models
      type: agent-router/v1alpha1/ai-route
      properties:
        gateway: ai
        models:
          - name: chat
            backends:
              - name: openai
                model: gpt-4o-mini
                weight: 3
              - name: azure
                model: gpt-4o-mini
                weight: 1
              - name: local
                model: llama-3.1-8b
                priority: 1
          - name: claude-sonnet-4
            backends:
              - name: anthropic
        tokenCosts:
          - key: llm_total_token
            type: TotalToken
```

An app then calls the Gateway's address the way it would call OpenAI:

```shell
curl http://<gateway address>/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model": "chat", "messages": [{"role": "user", "content": "Hello"}]}'
```

A backend is healthy once Agent Router has accepted it and its credentials policy; until then its status carries Agent
Router's reason. Agent Router reads the Secret only when a request needs it, so a missing Secret or a wrong key shows up
on the request, as the provider's own error (a 401 from OpenAI), not in the status. A route is healthy once accepted, and
its status lists its models.

## Token use

Agent Router counts the tokens of every request, input, output and total, and publishes them as the OpenTelemetry metric
`gen_ai.client.token.usage` (`gen_ai_client_token_usage` in Prometheus), by model and backend, from the external processor
beside each proxy, on port 1064 at `/metrics`. Point your Prometheus at the Envoy proxy pods to collect it.

`tokenCosts` on a route also writes each request's count into its metadata, under a key of its own, for Envoy Gateway's
rate limits and access logs to read: `InputToken`, `OutputToken`, `TotalToken` and the others, or `CEL` for an expression
over them, such as a weighted cost. Agent Router's QuotaPolicy, which enforces token budgets, needs a Redis-backed rate
limiter the addon doesn't install yet.

## MCP servers

`agent-router/v1alpha1/mcp-route` puts the tools of several MCP servers behind one endpoint on a Gateway, `/mcp` by
default, filtered by name per server. A server's own API key comes from a Secret by name, like a backend's, and
`auth` checks each caller's OAuth token against your issuer, as MCP's authorization asks.

## Self-hosted models in an InferencePool

KServe's LLMInferenceService runs models on llm-d and makes an InferencePool for each, from the Gateway API Inference
Extension, which routes each request to the model server best placed to take it. With `inferencePools=true`, Envoy
Gateway can send to them, and a route's backend of `kind: InferencePool` puts a self-hosted model behind the same
endpoint as the hosted ones. An InferencePool must be its model's only backend. The cluster needs the InferencePool CRD,
`inferencepools.inference.networking.k8s.io` at `v1`.

```shell
vela addon enable envoy-gateway aiGateway=true inferencePools=true
```

## Installing with Argo CD

Argo CD renders a chart without asking the cluster what's there, so Agent Router's chart would make a new webhook
certificate and new encryption seeds at every sync. With `installWith=argo`, the addon has cert-manager issue the
webhook's certificate instead (it enables the cert-manager addon, 3.0.0 or later, as a dependency), and a Job makes the
two seed Secrets once, `agent-router-file-id-seed` and `agent-router-mcp-session-seed`, which the chart then reads. The
seeds never pass through KubeVela. RBAC can't limit `create` to a name, so the Job's account may create any Secret in
the namespace; it only reads the two by name.

## Turning it off

`aiGateway=false`, or disabling the addon, uninstalls Agent Router's controller and its definitions, and turns Envoy
Gateway's extension manager off again. As with Envoy Gateway's, the CRDs stay.

Agent Router puts a finalizer on what its definitions make, so delete the Applications using `agent-router` definitions
first, while the controller is still there to let them go. Envoy proxies keep their external processor until they are
next restarted.

Agent Router never deletes the Secrets it writes for a Gateway's external processor, not when the Gateway goes and not
when the controller does, and they hold copies of the provider keys. Once a Gateway is gone, delete its Secrets by name
(for the Gateway `ai` in the namespace `ai`):

```shell
kubectl -n envoy-gateway-system get secret -o name | grep '^secret/ai-ai-[0-9a-f]\{12\}' | xargs kubectl -n envoy-gateway-system delete
```

Under Argo CD, the two seed Secrets, and the certificate's Secret cert-manager issued
(`self-signed-cert-for-mutating-webhook`), stay in the namespace. Once you're done with them:

```shell
kubectl -n envoy-gateway-system delete secret agent-router-file-id-seed agent-router-mcp-session-seed self-signed-cert-for-mutating-webhook
```
