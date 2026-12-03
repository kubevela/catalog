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
the Secret holding your Datadog keys, in the `datadog` namespace, on every cluster the addon deploys to:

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
organisation signs in at; it defaults to `datadoghq.com` (US1). Check it is running:

```shell
vela status addon-datadog-operator -n vela-system
kubectl -n datadog get datadogagent datadog
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.20 or later.

`version` is the chart's version, exact or a range within one major, at `2.28.0` (Datadog Operator 1.31.0) or later:
the oldest chart whose CRDs take everything the definitions write.

### Keys

The addon never takes a key. KubeVela records every object it applies in the cluster's ResourceTracker, the chart's
values and the DatadogAgent included, so a key in either would be stored there in plain text. The operator and the agent
read the keys from the Secret `credentialsSecret` names, `datadog-secret` by default, as `api-key` and `app-key`; a key
in `values` or in `agentSpec.global.credentials` is refused. The Secret is yours: the addon neither makes nor deletes it.

The application key is what the operator writes to Datadog's API with, so it needs the scopes for whatever the
`apiResources` controllers you turn on manage (monitors, SLOs, dashboards, synthetics and so on).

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

`clusterName` is one name for every cluster the addon deploys to. Leave it empty on EKS, GKE and AKS, where the Cluster
Agent finds each cluster's own; elsewhere, enable the addon per cluster (with `clusters`) to give each its name.

### Which resources the operator reconciles

The operator writes to Datadog's API only through the controllers `apiResources` turns on; each is off by default, as in
the chart. Their CRDs always install, so the definitions apply either way, and say which switch to turn on while
nothing picks them up.

| `apiResources` | Definitions it serves |
| --- | --- |
| `monitors` | `monitor` |
| `slos` | `slo` |
| `dashboards` | `dashboard` |
| `agentProfiles` | `agent-profile` |
| `genericResources` | `uptime-check`, `api-test`, `browser-test`, `catalog`, `catalog-entity`, `downtime`, `slo-correction`, `notification-rule`, `notebook` |

`metric` needs `features.externalMetrics`, and `autoscaler` needs `features.autoscaling`, on the agent rather than the
operator.

The operator watches every namespace, so these resources work in whichever namespace an Application deploys them to.
`watchNamespaces` narrows it.

### What disabling leaves

Disabling the addon deletes the DatadogAgent first, so the operator removes the agents it made, then the operator. The
Secret is yours and stays. With `keepCRDs` (the default), the Datadog CRDs stay too, whichever installer, and so does
every resource in them that an Application still holds; the operator is gone, so nothing reconciles them, and the
objects they made in Datadog stay in Datadog. Delete those Applications first, while the operator runs, to remove what
they made in Datadog.

With `keepCRDs=false`, the vela installer, Flux and Argo CD all delete the CRDs, and every Datadog resource on the
cluster with them, without the operator removing anything from Datadog.

To remove what is left, on each cluster the addon ran on:

```shell
kubectl get crd -o name | grep datadoghq.com | xargs kubectl delete
kubectl delete namespace datadog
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

## The service trait

`service` tags a component's workload with Datadog's unified service tags (`env`, `service`, `version`) and asks the
agent's admission controller to inject `DD_` variables, the agent's socket and, for a `language`, Datadog's tracing
library into its pods:

```yaml
traits:
  - type: datadog-operator/v1alpha1/service
    properties:
      env: prod
      version: 1.4.2
      language: java
```

It needs `features.admissionController`, on by default. The older `datadog` addon's `datadog` trait assumes an agent
someone installed by hand, and mounts its socket from the node itself; with this addon, use `service`.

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
`External`. The metric reports healthy once an autoscaler uses it: the Cluster Agent queries it only then.

To scale on Datadog's own recommendations instead, without an HPA, put the `autoscaler` trait on the workload, with
`features.autoscaling`. Use one or the other on a workload, not both, and not beside KubeVela's own `hpa` trait.

## What has been tested

The addon's tests render every definition and installer offline. On a k3d cluster (KubeVela 1.12, Kubernetes 1.35) it
has been checked without a Datadog key, so for the wiring only, with a dummy key in the Secret: the operator, the node
agent and the Cluster Agent start (the node agent stays unready on the key), on the cluster itself or on a spoke alone,
with the chart installed by KubeVela, Flux or Argo CD; chart `2.28.0` installs and moves to `2.33.0`, updating the CRDs
in place; `replicas`, `resources`, `nodeSelector`, `site`, `clusterName`, `features`, `agentSpec`, `imageRegistry`,
`keepCRDs` and a `values` override reach the chart or the DatadogAgent; and every definition's example applies. Those
the operator writes to Datadog report the `apiResources` switch they wait for, then Datadog's answer to the dummy key
(`403 Forbidden`); `metric` reports the same once an HPA reads it. The `service` trait's tags reached the pods and the
admission controller injected the tracer; `instrumentation`, `autoscaler` and `agent-profile` went healthy. Nothing has
reached Datadog from it.
