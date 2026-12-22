# kagent

Installs [kagent](https://kagent.dev) 0.10, which runs AI agents in the cluster as Kubernetes objects, with definitions
for the models, agents and MCP servers teams declare, and a trait that grants each agent the tools it may call, by name.
kagent's two charts, `kagent-crds` then `kagent`, install from `oci://ghcr.io/kagent-dev/kagent/helm` with the built-in
`helmchart` component on the hub cluster, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
kubectl create namespace kagent
kubectl -n kagent create secret generic kagent-openai --from-literal=OPENAI_API_KEY="$OPENAI_API_KEY"
vela addon enable kagent
```

Needs KubeVela 1.12 or later and Kubernetes 1.29 or later. kagent 1.x is a different product (Agent Substrate, a new
API group) and is refused.

The definitions are the `v1alpha1` API line of the `kagent` crate, so an Application names them in full, as
`type: kagent/v1alpha1/agent`; a bare `agent` is refused.

The addon differs from upstream's defaults on purpose: the built-in tool server is read-only, with no shell
(`toolServer.access=admin` is upstream's), no built-in agent runs unless named in `builtinAgents`, and no key is ever a
parameter: each comes from a Secret. The [addon docs](docs/index.md) cover installing, a first agent, tools and what an
agent can do, models and credentials, and the limitations.

## Tests

```shell
vela def test experimental/addons/kagent/tests
```
