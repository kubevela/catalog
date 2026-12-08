# Envoy Gateway (experimental)

Installs [Envoy Gateway](https://gateway.envoyproxy.io), Envoy as an implementation of the Kubernetes Gateway API, from
the project's `gateway-helm` OCI chart, after a Job applies the release's CRDs, into
`envoy-gateway-system`, on every cluster, or the ones `clusters` names. It creates the `envoy-gateway` GatewayClass, which Gateways name to be run by it.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable envoy-gateway                    # Envoy Gateway 1.10.0, with the Gateway API CRDs the cluster lacks
vela addon enable envoy-gateway installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
vela addon enable envoy-gateway aiGateway=true     # with Agent Router 1.3.0, formerly Envoy AI Gateway
```

| Definition | Type | What it is |
| --- | --- | --- |
| `envoy-gateway/v1alpha1/gateway` | Component | A Gateway API Gateway, with its listeners, that Envoy Gateway runs Envoy proxies for |
| `envoy-gateway/v1alpha1/http-route` | Trait | An HTTPRoute from a Gateway to the component's Service, by host name and path |
| `agent-router/v1alpha1/backend` | Component | With `aiGateway`: a model provider for Agent Router, its credentials read from a Secret by name |
| `agent-router/v1alpha1/ai-route` | Component | With `aiGateway`: one OpenAI-compatible endpoint, each model sent to its backends by weight and priority |
| `agent-router/v1alpha1/mcp-route` | Component | With `aiGateway`: one MCP endpoint for the tools of several MCP servers |

The definitions are the `v1alpha1` API line of the `envoy-gateway` crate, so an Application names each in full, as
`type: envoy-gateway/v1alpha1/gateway`.

This replaces the experimental envoy-gateway 0.1.0, which applied Envoy Gateway 0.2's manifests as raw resources.
An upgrade from 0.1.0 takes its install over in place with `migration.enabled=true`, keeping the Gateway API CRDs and
every Gateway and route: see Upgrading from v0.1.0 in `docs/upgrading.md`.

Needs KubeVela 1.12 or later and Kubernetes 1.34 or later. `version` is an exact Envoy Gateway version, at `1.4.0` or
later. The CRDs come from that release on GitHub, applied by a Job before the chart on every install and upgrade, so each
cluster needs to reach GitHub releases, or a mirror named in `crdsURL`. Disabling the addon leaves the CRDs.

`aiGateway=true` adds [Agent Router](https://theagentrouter.ai), formerly Envoy AI Gateway: its controller chart, its
CRDs in the same Job, Envoy Gateway configured for it, and the `agent-router` crate's definitions. Provider keys come
from Secrets by name, made by hand or with the `agent-router-credentials` config template; no definition takes one. See
`docs/agent-router.md`.

## Tests

```shell
vela def test experimental/addons/envoy-gateway/tests
```
