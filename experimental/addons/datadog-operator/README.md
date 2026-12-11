# Datadog Operator (experimental)

Installs the [Datadog Operator](https://docs.datadoghq.com/containers/datadog_operator/) from Datadog's chart into
`datadog`, on every cluster, or the ones `clusters` names, and a DatadogAgent from the addon's parameters, which the
operator turns into the Datadog Agent on every node and the Cluster Agent. Its definitions write the Datadog resources
service teams own beside their Applications.

It's in the catalog's experimental registry, which the first line adds. Create the keys' Secret first, on every cluster:

```shell
kubectl create namespace datadog
kubectl create secret generic datadog-secret -n datadog --from-literal api-key=<API key> --from-literal app-key=<app key>
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable datadog-operator site=datadoghq.eu                      # operator and agent
vela addon enable datadog-operator apiResources.monitors=true             # and reconcile DatadogMonitors
vela addon enable datadog-operator installWith=flux                       # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `datadog-operator/v1alpha1/monitor` | Component | A DatadogMonitor |
| `datadog-operator/v1alpha1/slo` | Component | A DatadogSLO: metric, monitor or time-slice |
| `datadog-operator/v1alpha1/dashboard` | Component | A DatadogDashboard |
| `datadog-operator/v1alpha1/metric` | Component | A DatadogMetric, an HPA's external metric `datadogmetric@<namespace>:<name>` |
| `datadog-operator/v1alpha1/agent-profile` | Component | A DatadogAgentProfile: agent settings for some nodes |
| `datadog-operator/v1alpha1/api-test` | Component | A Synthetic API test: HTTP, SSL, DNS or TCP |
| `datadog-operator/v1alpha1/browser-test` | Component | A Synthetic browser test |
| `datadog-operator/v1alpha1/catalog-entity` | Component | A Software Catalog system, datastore, queue or API |
| `datadog-operator/v1alpha1/downtime` | Component | A downtime muting monitors |
| `datadog-operator/v1alpha1/slo-correction` | Component | A window an SLO leaves out |
| `datadog-operator/v1alpha1/notification-rule` | Component | A monitor notification rule |
| `datadog-operator/v1alpha1/notebook` | Component | A notebook |
| `datadog-operator/v1alpha1/service` | Trait | Unified service tags, the logs source, and the admission controller's `DD_` variables |
| `datadog-operator/v1alpha1/monitors` | Trait | Preset and custom DatadogMonitors for the workload: restarts, CrashLoopBackOff, unavailable replicas, APM error rate and latency |
| `datadog-operator/v1alpha1/slos` | Trait | Availability and latency DatadogSLOs for the workload's service, from its APM trace metrics |
| `datadog-operator/v1alpha1/autoscaler` | Trait | A DatadogPodAutoscaler on the workload |
| `datadog-operator/v1alpha1/instrumentation` | Trait | A DatadogInstrumentation: tracers, checks, OpenMetrics endpoints, and logs with their filter rules for the workload |
| `datadog-operator/v1alpha1/collection` | Trait | What the agent collects from the pods: logs and metrics on or off, per pod or container, extra tags, how pods reach the agent |
| `datadog-operator/v1alpha1/uptime-check` | Trait | A Synthetic HTTP test of the component's endpoint |
| `datadog-operator/v1alpha1/catalog` | Trait | The component as a Software Catalog service |

The synthetic tests, catalog entries, downtimes, SLO corrections, notification rules and notebooks write
DatadogGenericResources. Each kind of resource is reconciled only once its `apiResources` switch is
on; their CRDs install either way.

Needs KubeVela 1.12 or later and Kubernetes 1.20 or later. `version` is the chart's, exact or a range within one major,
at `2.28.0` or later. The addon never takes a Datadog key: keys in `values` or `agentSpec` are refused, since KubeVela
records both in the ResourceTracker. `features.autoscaling` needs `clusterName` off EKS, GKE and AKS. The addon's
status doesn't follow the agent: check `kubectl -n datadog get datadogagent datadog`. Disabling it deletes the
DatadogAgent and waits for the operator to remove the agents, then the operator, and leaves the CRDs (with
`keepCRDs`), the Secret, and the Cluster Agent's webhooks and ConfigMaps; the guide lists them and how to remove them.

See [docs/index.md](docs/index.md) for the guide.

## Tests

```shell
vela def test experimental/addons/datadog-operator/tests
```
