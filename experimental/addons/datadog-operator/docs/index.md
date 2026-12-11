---
title: Datadog Operator
---

The datadog-operator addon installs the [Datadog Operator](https://docs.datadoghq.com/containers/datadog_operator/) and,
by default, a DatadogAgent, which the operator turns into the Datadog Agent on every node and the Cluster Agent. Its
definitions write the Datadog resources service teams own beside their Applications: monitors, SLOs, dashboards,
DatadogMetrics for autoscaling, synthetic tests, catalog entries, downtimes and notebooks. The operator keeps each one
in step with your Datadog organisation.

The addon's definitions are the `v1alpha1` API line of the `datadog-operator` crate, so an Application names each one
in full, as `datadog-operator/v1alpha1/monitor`; the installed definition is `datadog-operator-v1alpha1-monitor`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/datadog-operator/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds. Before enabling it, create
the Secret holding your Datadog keys, in the `datadog` namespace, on every cluster the addon deploys to. The operator
reads it as it starts: without it, its pod waits in `CreateContainerConfigError` until the Secret exists.

```shell
kubectl create namespace datadog
kubectl create secret generic datadog-secret -n datadog \
  --from-literal api-key=<your API key> --from-literal app-key=<your application key>
```

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable datadog-operator site=datadoghq.eu
```

This installs the Datadog Operator chart `2.33.0` from `https://helm.datadoghq.com` into `datadog`, on every cluster,
or the ones `clusters` names, then a DatadogAgent named `datadog` beside it. `site` is the Datadog site your
organisation signs in at; it defaults to `datadoghq.com` (US1).

The addon reports healthy once the chart is installed and the DatadogAgent applied; it does not wait for the agent, so
a wrong key or a node the agent can't run on shows in the DatadogAgent, not in the addon's status. Check both:

```shell
vela status addon-datadog-operator -n vela-system
kubectl -n datadog get datadogagent datadog
kubectl -n datadog get pods
```

`AGENT` and `CLUSTER-AGENT` read `Running` once every pod is ready. A node agent that stays `Progressing`, with its
`agent` container unready, usually has a key Datadog refuses: the operator logs `cannot validate datadog credentials:
403 Forbidden`, and the agent logs `API Key invalid`. Correct the Secret; the pods pick it up when they restart
(`kubectl -n datadog rollout restart daemonset/datadog-agent deployment/datadog-cluster-agent`).

The addon needs KubeVela 1.12 or later, and Kubernetes 1.20 or later.

`version` is the chart's version, exact or a range within one major, at `2.28.0` (Datadog Operator 1.31.0) or later:
the oldest chart whose CRDs take everything the definitions write. `vela addon upgrade` keeps every parameter you don't
give it, so after a range such as `'version=^2.28.0'`, pin an exact version again by naming it: `vela addon upgrade
datadog-operator version=2.33.0`.

### Keys

The addon never takes a key. KubeVela records every object it applies in the cluster's ResourceTracker, the chart's
values and the DatadogAgent included, so a key in either would be stored there in plain text. The operator and the agent
read the keys from the Secret `credentialsSecret` names, `datadog-secret` by default, as `api-key` and `app-key`; a key
in `values` or in `agentSpec.global.credentials` is refused. The Secret is yours: the addon neither makes nor deletes it,
unless its keys come from a secret store (below).

The application key is what the operator writes to Datadog's API with, so it needs the scopes for whatever the
`apiResources` controllers you turn on manage (monitors, SLOs, dashboards, synthetics and so on).

### Keys from a secret store

With `secretSource=external-secrets`, the keys come from a store you already run instead of a Secret you make on each
cluster. The addon makes an ExternalSecret that keeps `credentialsSecret` in `datadog` on every cluster it deploys to,
before the operator, and applies the `datadog` namespace for it, taking it over if it is already there. It needs the
[external-secrets](/addons/catalog/external-secrets) addon 1.0.0 or later, which `vela addon enable` installs first,
and the store on every one of those clusters. `apiKey.key` and `appKey.key` are where the keys sit in the store, with
`property` for a structured secret:

```shell
vela addon enable datadog-operator site=datadoghq.eu secretSource=external-secrets \
  secretStore.name=platform apiKey.key=datadog/api-key appKey.key=datadog/app-key
```

`secretStore.kind` is `ClusterSecretStore` by default; a `SecretStore` has to be in `datadog`. External Secrets reads
the store again every `secretStore.refreshInterval`, an hour by default, and the pods take a rotated key when they
restart, as above.

### The agent

The DatadogAgent comes from the addon's parameters: `site`, `clusterName`, `credentialsSecret`, `imageRegistry` and the
`features` group, which turns on APM, log collection, live processes, network and service monitoring, the admission
controller, cluster checks, the external metrics server and workload autoscaling. Anything else in DatadogAgent v2alpha1,
such as another feature or the node agent's tolerations, goes in `agentSpec`, which is merged over what the parameters
set and wins:

```yaml
agentSpec:
  override:
    nodeAgent:
      tolerations:
        - operator: Exists
```

Set `agent=false` to install the operator alone and write your own DatadogAgent.

`clusterName` is one name for every cluster the addon deploys to. On EKS, GKE and AKS the Cluster Agent finds each
cluster's own, so it can stay empty there. Anywhere else, set it whenever `features.autoscaling` is on: without a
cluster name the Cluster Agent exits at start (`autoscaling is enabled but no cluster name detected`) and restarts
until it has one. To give each cluster its own name, enable the addon per cluster, with `clusters`.

### Which resources the operator reconciles

The operator writes to Datadog's API only through the controllers `apiResources` turns on; each is off by default, as in
the chart. Their CRDs always install, so the definitions apply either way, and say which switch to turn on while
nothing picks them up.

| `apiResources` | Definitions it serves |
| --- | --- |
| `monitors` | `monitor`, the `monitors` trait |
| `slos` | `slo`, the `slos` trait |
| `dashboards` | `dashboard` |
| `agentProfiles` | `agent-profile` |
| `genericResources` | `uptime-check`, `api-test`, `browser-test`, `catalog`, `catalog-entity`, `downtime`, `slo-correction`, `notification-rule`, `notebook` |

`metric` needs `features.externalMetrics`, and `autoscaler` needs `features.autoscaling`, on the agent rather than the
operator.

The operator watches every namespace, so these resources work in whichever namespace an Application deploys them to.
`watchNamespaces` narrows it.

### What disabling leaves

Disabling the addon deletes the DatadogAgent first and waits until it is gone, which it is only once the operator has
removed the node agent, the Cluster Agent and their cluster roles. Then the operator goes. This holds for every
installer, on the hub or on other clusters. `vela addon disable` returns before the agents are gone, and the addon's
Application goes once they are, about 15 seconds on a one-node cluster.

Disabling the addon is refused while Applications still use its definitions. Delete them first, while the operator
runs, so it removes what they made in Datadog. A Datadog resource left in a CRD with no operator is never reconciled,
and what it made in Datadog stays there.

The Secret is yours and stays; with `secretSource=external-secrets`, the ExternalSecret and the Secret it kept go after
the operator, and the `datadog` namespace stays. With `keepCRDs` (the default) the Datadog CRDs stay too, whichever installer, with
anything still in them: with `features.autoscaling`, that includes the cluster-wide DatadogPodAutoscalerClusterProfiles
`datadog-optimize-balance`, `datadog-optimize-cost` and `datadog-optimize-performance`. With `keepCRDs=false` the vela
installer, Flux and Argo CD all delete the CRDs, and every Datadog resource on the cluster with them, without the
operator removing anything from Datadog.

The Cluster Agent makes some objects of its own as it runs, which nothing deletes:

- `MutatingWebhookConfiguration` and `ValidatingWebhookConfiguration` `datadog-webhook`, cluster-wide, pointing at the
  deleted `datadog-admission-controller` Service. They fail open, so pods are still admitted, but the API server
  still calls them for every pod it admits;
- ConfigMaps `datadog-cluster-id`, `datadog-leader-election` and `datadog-token`, and Secret `webhook-certificate`, in
  `datadog`;
- the operator's Lease `datadog-operator-lock`, in `datadog`. While it is there, an operator enabled again waits about
  a minute for it to expire before it starts work.

To remove what is left, on each cluster the addon ran on:

1. Delete the Cluster Agent's webhooks:

   ```shell
   kubectl delete mutatingwebhookconfiguration,validatingwebhookconfiguration datadog-webhook
   ```

2. Delete the Datadog CRDs, if `keepCRDs` kept them, and every Datadog resource with them:

   ```shell
   kubectl get crd -o name | grep datadoghq.com | xargs kubectl delete
   ```

3. Delete the `datadog` namespace, with the Secret, the Cluster Agent's ConfigMaps and the Lease:

   ```shell
   kubectl delete namespace datadog
   ```

If the disable never finishes, the operator went before it could remove the agents (it crashed, or was deleted by
hand), and the DatadogAgentInternal `datadog` waits on its finalizer. Release it, then delete what the operator would
have:

```shell
kubectl -n datadog patch datadogagentinternal datadog --type=merge -p '{"metadata":{"finalizers":null}}'
kubectl get clusterrolebinding,clusterrole -o name | grep '/datadog-' | xargs kubectl delete
```

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. KubeVela applies the DatadogAgent itself, after the HelmRelease or Application; until the chart's CRDs exist,
it retries.

### Values

`values` sets any of the chart's values, over what the parameters set; see the chart's
[values for 2.33.0](https://github.com/DataDog/helm-charts/blob/datadog-operator-2.33.0/charts/datadog-operator/values.yaml).
Every parameter is on the [parameters page](/addons/catalog/datadog-operator/parameters).

Already running datadog-operator, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already
running datadog-operator?](/addons/catalog/datadog-operator/already-running) has what the addon does with it, what it
refuses, and how to hand it over.

## The service trait

`service` tags a component's workload with Datadog's unified service tags (`env`, `service`, `version`), names its
logs' source, and asks the agent's admission controller to inject `DD_` variables and the agent's socket into its pods:

```yaml
traits:
  - type: datadog-operator/v1alpha1/service
    properties:
      env: prod
      version: 1.4.2
```

It needs `features.admissionController`, on by default. The older `datadog` addon's `datadog` trait assumes an agent
someone installed by hand, and mounts its socket from the node itself; with this addon, use `service`.

To trace the service, add the `instrumentation` trait with the tracer for its language; Single Step Instrumentation
injects it into the pods:

```yaml
traits:
  - type: datadog-operator/v1alpha1/instrumentation
    properties:
      apm:
        tracers:
          java: "1"
```

## Logs and metrics from a workload

The agent collects every container's logs (`features.logs`, on by default) and runs the checks it finds. Two traits
shape what it collects from one workload.

`instrumentation` writes the workload's DatadogInstrumentation, which Datadog recommends over annotations, and allows
one per workload, so a workload's tracers, checks, OpenMetrics endpoints and log settings all go in it. Each `logs`
entry takes `rules`, applied in order to every line before it leaves the node:

| Rule | Does |
| --- | --- |
| `exclude` | drops lines matching `pattern` |
| `include` | keeps only lines matching `pattern`; with several, a line must match every one |
| `mask` | replaces each match of `pattern` with `replacement`, which may use the groups as `$1` |
| `multiLine` | starts a new log at each line matching `pattern`, joining the lines after it, such as a stack trace |
| `excludeTruncated` | drops lines the agent cut short for being too long |

Patterns are Go regular expressions. `autoMultiLine` lets the agent find multi-line logs itself (on by default from
Agent 7.82).

```yaml
traits:
  - type: datadog-operator/v1alpha1/instrumentation
    properties:
      logs:
        - source: python
          rules:
            - type: exclude
              name: health-checks
              pattern: GET /healthz
      openmetrics:
        - port: metrics
          namespace: orders
          metrics:
            - orders_placed_total
```

`openmetrics` scrapes a Prometheus endpoint into Datadog, each kept metric as `<namespace>.<metric>`. A port given by
name must be one the container declares, as a `webservice` port with a `name` is. Name the metrics to keep: each is
a Datadog custom metric, so `.*` keeps them all, at a cost.

For charts and workloads that already carry `prometheus.io/scrape: "true"`, `features.prometheusScrape` has the agent
scrape all of them, at `prometheus.io/port` and `prometheus.io/path`. It is off by default, for the same cost.

`collection` sets what the agent reads from the pods' annotations: `logs: false` or `metrics: false` keeps them out of
Datadog, for the pods or, under `containers`, one container such as a proxy sidecar. `tags` adds tags to everything
the pods send, and `configMode` picks how their tracers reach the agent (`hostip`, `service`, `socket` or `csi`).

```yaml
traits:
  - type: datadog-operator/v1alpha1/collection
    properties:
      tags:
        team: orders
      containers:
        - name: proxy
          logs: false
```

## Monitors and SLOs for a workload

The `monitors` trait gives a workload the monitors most services want without writing a query, one DatadogMonitor
each, named `<component>-<preset>`:

| Preset | On by default | Alerts when |
| --- | --- | --- |
| `restarts` | yes | the workload's containers restart more than `critical` times (3) in the window |
| `crashLoop` | yes | a container waits in `CrashLoopBackOff` |
| `unavailable` | yes | replicas stay unavailable for the whole window; not for Jobs and CronJobs |
| `errorRate` | no | more than `critical` percent (5) of the service's requests fail |
| `latency` | no | a percentile (p99) of the service's request latency passes `critical` seconds (1) |

The Kubernetes presets read the cluster's kube-state metrics, scoped to the workload's namespace and name. The APM
presets read the service's trace metrics, `trace.<operation>.hits`, `.errors` and the `trace.<operation>` latency
distribution, scoped to `service` (the component's name unless set) and `env`, as the `service` trait tags them, so
they need the service traced. `operation` is the span name the tracer gives the service's requests: `http.request`
unless set, `servlet.request` for Java, `express.request` for Express, `flask.request` for Flask. Check the name in
APM's service page if a monitor reports no data.

`recipients` (`@slack-...`, `@pagerduty-...`, an email) go at the end of every monitor's message, and `priority` and
`tags` reach every monitor, which also carries `service:` and `env:` tags. `custom` adds monitors of your own in the
`monitor` component's shape, named `<component>-<name>`. The trait is healthy once Datadog has every monitor; one
alerting is its state, in the trait's details, and never makes the Application unhealthy.

The `slos` trait does the same for SLOs, from the same trace metrics, with no queries to write: `availability`, the
share of requests without an error (a metric SLO), and `latency`, the share of minutes in which p99 (or p95) stays
under `threshold` seconds (a time-slice SLO), each with its `target`, `warning` and `timeframe`, named
`<component>-availability` and `<component>-latency`. It is `slos` beside the `slo` component, since one crate line
can't hold two definitions of one name.

```yaml
traits:
  - type: datadog-operator/v1alpha1/monitors
    properties:
      env: prod
      recipients: ["@slack-shop-alerts"]
      errorRate:
        enabled: true
  - type: datadog-operator/v1alpha1/slos
    properties:
      env: prod
      availability:
        target: 99.9
```

Both need their `apiResources` switch, `monitors` and `slos`. The `monitor` and `slo` components stay for anything
the traits don't cover, and for monitors not tied to one workload.

## Autoscaling on a Datadog metric

A `metric` component makes a Datadog query an external metric, which a HorizontalPodAutoscaler reads as
`datadogmetric@<namespace>:<component name>`. It needs `features.externalMetrics`:

```yaml
components:
  - name: orders-queue
    type: datadog-operator/v1alpha1/metric
    properties:
      query: avg:rabbitmq.queue.messages{queue:orders}
```

An HPA in the `shop` namespace then scales on it as `metric: {name: "datadogmetric@shop:orders-queue"}`, of type
`External`. The metric reports healthy once an autoscaler uses it: the Cluster Agent queries it only then, and until
then it says `Waiting for an autoscaler to use datadogmetric@shop:orders-queue`. If it still says so once an HPA reads
it, check `features.externalMetrics` is on.

To scale on Datadog's own recommendations instead, without an HPA, put the `autoscaler` trait on the workload, with
`features.autoscaling`, and `clusterName` off EKS, GKE and AKS (see [The agent](#the-agent)). Use one or the other on a workload, not both, and not beside KubeVela's own `hpa` trait.

## What has been tested

The addon's tests render every definition and installer offline. On a k3d cluster (KubeVela 1.12, Kubernetes 1.35) it
has been checked without a Datadog key, so for the wiring only, with a dummy key in the Secret: the operator, the node
agent and the Cluster Agent start (the node agent stays unready on the key, and the addon's status stays healthy), on
the cluster itself or on a spoke alone, with the chart installed by KubeVela, Flux or Argo CD; chart `2.28.0` installs
and moves to `2.33.0`, updating the CRDs in place; `replicas`, `resources`, `nodeSelector`, `site`, `clusterName`,
`features`, `agentSpec`, `imageRegistry`, `keepCRDs` and a `values` override reach the chart or the DatadogAgent; and
every definition's example applies. Those the operator writes to Datadog report the `apiResources` switch they wait
for, then Datadog's answer to the dummy key (`403 Forbidden`); `metric` waits for an autoscaler, then reports the same
once an HPA reads it. The `service` trait's tags and `DD_` variables reached the pods with no tracer; `instrumentation`'s
`apm.tracers` alone injected the Python tracer, once the pods restarted; `autoscaler` and `agent-profile` went healthy.
The `monitors` and `slos` traits' examples made five DatadogMonitors and two DatadogSLOs with the queries above, waited
for `apiResources.monitors` and `apiResources.slos`, then reported Datadog's `403 Forbidden` for each. Disabling removed the agents before the operator,
leaving what [What disabling leaves](#what-disabling-leaves) lists, with KubeVela on the cluster itself, with Argo CD,
and on a spoke; and with Flux in an earlier run. Nothing has reached Datadog from it.
