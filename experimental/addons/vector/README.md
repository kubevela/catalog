# Vector

Installs [Vector](https://vector.dev)'s node agent on every node, so every pod's logs are collected, and lets each team
decide where its own logs go from its Applications. The chart installs with the built-in `helmchart` component on every
cluster, or the ones `clusters` names, or through Flux or Argo CD. Where the Datadog Agent already reads every pod's
logs, `source=datadog-agent` takes them from it instead, into a Vector collector.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
kubectl create namespace vector
kubectl -n vector create secret generic vector-sink-credentials --from-literal=loki-user=... --from-literal=loki-password=...
vela addon enable vector 'sinks[0].name=platform-loki' 'sinks[0].type=loki' 'sinks[0].endpoint=http://loki.o11y:3100'
```

| Definition | Type | What it is |
| --- | --- | --- |
| `vector/v1alpha1/logs` | Trait | Sends a component's logs to the platform's sinks, parsed, filtered, transformed and sampled on the way |
| `vector/v1alpha1/log-metrics` | Trait | Turns a component's logs into Prometheus metrics, served by the node agents |
| `vector/v1alpha1/aggregator` | Component | A Vector of the team's own, fed every log of its namespace and what its pods push (JSON over HTTP, or OpenTelemetry), with sinks of its own |

The definitions are the `v1alpha1` API line of the `vector` crate, so an Application names them in full, as
`type: vector/v1alpha1/logs`; a bare `logs` is refused.

Needs KubeVela 1.12 or later and Kubernetes 1.30 or later. Everything installs into the `vector` namespace, which is
fixed: teams' aggregators reach the relay there by name.

## Tests

```shell
vela def test experimental/addons/vector/tests
experimental/addons/vector/tests/gate/test.sh    # the gate, against Vector's own validator (docker)
experimental/addons/vector/tests/datadog/test.sh # the collector's namespace check, with vector test (docker)
```
