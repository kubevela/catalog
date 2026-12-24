---
title: KEDA
---

The keda addon installs [KEDA](https://keda.sh), which scales workloads on the events behind them: CPU and memory, a
Prometheus query, a queue or stream's backlog, a metrics API, Datadog, cron windows, and 70 more scalers, down to zero
where the triggers allow. It gives application teams the [`keda/v1alpha1/autoscaler`](#scaling-a-workload) trait, the
[`keda/v1alpha1/scaled-job`](#running-jobs-for-work-waiting) component, credentials through the
[`keda/v1alpha1/trigger-auth`](#credentials) component and the `keda-credentials` config template, a
[`keda/v1alpha1/pause-autoscaling`](#pausing) workflow step and, with the HTTP add-on, the
[`keda/v1alpha1/http-autoscaler`](#scaling-on-http-traffic) trait. Each has its own reference page, linked from the
[addon's overview](/addons/catalog/keda/).

These are the `v1alpha1` API line of the `keda` crate, so an Application names each one in full, as
`keda/v1alpha1/autoscaler`, which stays on that line when a later one ships beside it. The installed definition is
`keda-v1alpha1-autoscaler`. See [Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's
definitions are named. The released `keda-auto-scaler` trait still ships, as it was.

:::info
Version 3.0.0 of the addon needs KubeVela 1.12 or later. It installs KEDA 2.21 with the built-in
[`helmchart`](/docs/next/end-user/components/references#helmchart) component and no longer needs the fluxcd addon.
Coming from 2.x, which installed KEDA 2.8? See [Upgrading from 2.x](/addons/catalog/keda/upgrading#upgrading-from-2x):
the upgrade is refused until you set `namespace=kube-system`.
:::

## Install

```shell
vela addon enable keda
```

This installs KEDA chart `2.21.1` from `https://kedacore.github.io/charts` into the `keda` namespace, on every cluster
KubeVela manages. Check it is running:

```shell
vela status addon-keda -n vela-system
```

KEDA 2.21 needs Kubernetes 1.34 or later, and KEDA 2.20 needs 1.33, as [KEDA's support
matrix](https://keda.sh/docs/2.21/operate/cluster/#kubernetes-compatibility) says. On Kubernetes 1.33, pin the older
minor:

```shell
vela addon enable keda version=2.20.2
```

`version` takes an exact version or a range within 2.x from 2.20.0 on, such as `~2.21.0`, passed to the installer as
written. The typed AWS, GCP and Azure triggers, and the check on the `other` trigger type, come from KEDA 2.21.1's
scaler schema, so a range that moves KEDA to a later minor can bring settings they don't know yet: pin an exact
version if you rely on them. On 2.20, a setting 2.21 added is passed to KEDA, which ignores it.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/keda/parameters) page.

A parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter is a free-form override of the [chart's
values](https://artifacthub.io/packages/helm/kedacore/keda/2.21.1?modal=values), keyed by chart, applied over what
the parameters set, e.g. `values.keda.operator.revisionHistoryLimit=3`. Nothing checks it, so use it at your own risk.

The addon installs and upgrades KEDA's CRDs with the chart, and keeps them when the addon is disabled, so every
ScaledObject, ScaledJob and TriggerAuthentication survives. Set `keepCRDs=false` to have them removed with the addon.

### Installing with Flux or Argo CD

By default the chart installs with KubeVela's built-in `helmchart` component. If your platform runs its charts through
Flux or Argo CD, the addon can hand KEDA to them instead:

| `installWith` | The addon creates | Needs |
| --- | --- | --- |
| `vela` (default) | The Helm release, through `helmchart` | Nothing else |
| `flux` | A `HelmRepository` and a `HelmRelease` in `vela-system` | The fluxcd addon 4.0.0 or later |
| `argo` | An Argo CD `Application` in the `argocd` namespace, syncing automatically | The argocd addon 1.0.0 or later |

```shell
vela addon enable keda installWith=flux
```

`vela addon enable` installs fluxcd or argocd first if they are missing. Both versions are in the experimental registry
for now, so add it first:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
```

### One external metrics provider

Kubernetes serves external metrics, the API every KEDA trigger but cpu and memory reaches the HPA through, from one
APIService, `v1beta1.external.metrics.k8s.io`, and it has to be KEDA's. If something else already registered it (a
prometheus-adapter installed by Helm, the Datadog Cluster Agent's external metrics, or KEDA installed a second time),
what happens depends on the installer:

| `installWith` | With another provider registered |
| --- | --- |
| `vela` or `flux` | Helm refuses the install, naming the APIService and its "invalid ownership metadata". Nothing changes until you remove the other provider's APIService, or choose which one the cluster keeps. |
| `argo` | Argo CD applies over it and takes the APIService for KEDA, quietly. The other provider's HPAs stop getting metrics. |

So check first:

```shell
kubectl get apiservice v1beta1.external.metrics.k8s.io -o jsonpath='{.spec.service.namespace}/{.spec.service.name}'
```

KEDA reads Prometheus directly, so it needs no prometheus-adapter beside it, and on Datadog, KEDA's `datadog` trigger
without `clusterAgent` reads Datadog's API without the Cluster Agent's metrics API.

### The HTTP add-on

`httpAddon=true` installs the [KEDA HTTP add-on](https://kedacore.github.io/http-add-on/) as a second chart, version
`0.16.0`, after KEDA and into the same namespace. It puts an interceptor in front of a workload's Service, so the
workload can scale to zero and wake on the next request, through the [`http-autoscaler`](#scaling-on-http-traffic)
trait. `httpAddonVersion` takes 0.14.0 or later. With `installWith=argo`, the add-on's CRDs go when the addon is
disabled, as its chart has no way to mark them kept for Argo CD.

## Already running KEDA

| You installed KEDA with | Enable the addon with |
| --- | --- |
| The keda addon 2.x | `namespace=kube-system`: see [Upgrading from 2.x](/addons/catalog/keda/upgrading#upgrading-from-2x) |
| `helm install keda` into the `keda` namespace | The defaults. The addon adopts the Helm release in place, with no reinstall. |
| Anything else: your own Flux or Argo CD app, your cloud provider | `chartInstall=false`. The addon installs the definitions only, and KEDA stays where it is. |

[Already running keda?](/addons/catalog/keda/already-running) has what each installer does with a release it finds, what
the addon refuses, and how to let your own Argo CD Application or Flux HelmRelease go.

## Scaling a workload

The `keda/v1alpha1/autoscaler` trait makes a ScaledObject for the component's Deployment or StatefulSet. KEDA scales to
the highest replica count any trigger asks for, between `minReplicas` and `maxReplicas`:

```yaml
traits:
  - type: keda/v1alpha1/autoscaler
    properties:
      minReplicas: 2
      maxReplicas: 20
      triggers:
        - name: cpu
          type: cpu
          value: 70
        - name: requests
          type: prometheus
          serverAddress: http://prometheus-server.o11y-system.svc:9090
          query: sum(rate(http_requests_total{app="shop"}[2m]))
          threshold: 50
```

The common scalers have a typed form, with only their own fields: `cpu`, `memory`, `prometheus`, `kafka`, `rabbitmq`,
`redis`, `redis-streams`, `nats-jetstream`, `metrics-api`, `kubernetes-workload`, `datadog` and `cron`, and AWS's,
GCP's and Azure's services, from SQS and Kinesis to Pub/Sub and Event Hubs: see
[AWS, GCP and Azure](/addons/catalog/keda/cloud-scalers). Every other scaler is `type: other`, naming it in `scaler` and its
settings in `metadata`, as [KEDA's scaler page](https://keda.sh/docs/2.21/scalers/) names them. Those settings are
checked against KEDA's own scaler schema when the Application is applied: an unknown setting is refused with the ones
the scaler reads, and so is a secret written into `metadata`, which belongs in a [TriggerAuthentication](#credentials).

On the prometheus-server addon, Prometheus is at `http://prometheus-server.o11y-system.svc:9090`.

`minReplicas: 0` scales the workload to zero while no trigger is active. CPU and memory can't wake it from zero, as
nothing runs to measure, so pair them with an event trigger for that.

The trait reports the ScaledObject's health: ready, active and on which triggers, in fallback, or paused, and why KEDA
can't scale it when it can't.

### Why not hpa, cpuscaler or scaler

The autoscaler is refused beside KubeVela's `hpa`, `cpuscaler` and `scaler` traits, the released `keda-auto-scaler`,
the `http-autoscaler` and the datadog-operator addon's autoscaler. KEDA makes and drives an HPA of its own, so a second
HPA on the same workload fights it for the replica count. `scaler` makes no HPA, but it sets `spec.replicas` on every
apply, and KubeVela applies again on each reconcile, so it drags the workload back to its count each time KEDA moves
it. Set the floor with `minReplicas` instead. To have KEDA take over an HPA already there, name it in `hpaName` with
`transferHPAOwnership: true`.

### Schedules, and moving from cronhpa

`schedules` are cron windows: between `start` and `end`, the workload runs at least `replicas`; outside every window,
what `minReplicas` and the triggers say. A schedule beside a cpu trigger keeps a floor for the working day while CPU
scales above it.

```yaml
traits:
  - type: keda/v1alpha1/autoscaler
    properties:
      minReplicas: 2
      triggers:
        - name: cpu
          type: cpu
          value: 70
      schedules:
        - name: office-hours
          start: 0 8 * * 1-5
          end: 0 20 * * 1-5
          timezone: Europe/Dublin
          replicas: 10
```

The cronhpa addon sets a size at each job's schedule, a step at a time; a schedule here holds a floor through a window.
Its daily and weekly jobs map over, its exclusions and one-offs don't:

| cronhpa | `schedules` |
| --- | --- |
| Jobs "08:00 set 10" and "20:00 set 2" | One window, `start: 0 8 * * *`, `end: 0 20 * * *`, `replicas: 10`, with `minReplicas: 2` |
| Six-field schedules, seconds first (`0 0 8 * * *`) | Five fields only (`0 8 * * *`); six are refused, naming the seconds |
| `excludeDates`, to skip holidays | Nothing like it. [Pause](#pausing) the trait for the day instead |
| `runOnce` | Nothing like it |
| A target size below what an HPA on the workload wants | KEDA takes the highest of the windows and triggers, so lower the floor with `minReplicas` |

The keda addon doesn't touch CronHorizontalPodAutoscalers: move each by hand, then remove it, and the `cronhpa` trait
from the Application.

## Running Jobs for work waiting

The `keda/v1alpha1/scaled-job` component runs its container as Kubernetes Jobs, one for each unit of work waiting, up
to `maxReplicas`, and none while there is nothing to do. It suits work that a Deployment scaling in would cut off
halfway: video transcodes, builds, batch imports. It takes the same triggers as the autoscaler, except cpu and memory.

## Credentials

Triggers read credentials from a TriggerAuthentication, named in their `authentication`, never from the Application.
The `keda-credentials` config template writes them as a Secret, keyed by the names KEDA reads, so the people who hold
the credentials and the people who write the Application needn't be the same:

```shell
vela config create rabbitmq --template=keda-credentials -n shop type=rabbitmq host=amqp://shop:PASSWORD@rabbitmq.queues.svc:5672/
```

To share one Config across namespaces, make it once in `vela-system` and copy it to each namespace that uses it.
The copies are Secrets of the same name, so a trigger-auth names it the same way everywhere:

```shell
vela config create rabbitmq -n vela-system --template keda-credentials type=rabbitmq host=amqp://...
vela config distribute rabbitmq -t local/shop -t local/orders
```

The `keda/v1alpha1/trigger-auth` component reads it by its type, and a trigger names the component:

```yaml
components:
  - name: rabbitmq
    type: keda/v1alpha1/trigger-auth
    properties:
      credentials:
        secret: rabbitmq
        type: rabbitmq
```

`scope: cluster` makes a ClusterTriggerAuthentication instead, for triggers in any namespace, reading Secrets from
KEDA's own namespace. A trigger-auth also takes other Secrets, ConfigMaps, the workload's environment, a cloud pod
identity, HashiCorp Vault, bound service account tokens and the Datadog Cluster Agent. For pod identity, KEDA's own
ServiceAccount needs the identity too: set the addon's `podIdentity`. Which credentials each cloud's triggers read is
on [AWS, GCP and Azure](/addons/catalog/keda/cloud-scalers#signing-in).

`restrictSecretAccess=true` keeps KEDA to Secrets in its own namespace, which suits a cluster whose tenants mustn't
reach each other's Secrets through KEDA: TriggerAuthentications reading a Secret then fail, and ClusterTriggerAuthentications
keep working.

### Service account tokens, from KEDA 2.21

KEDA 2.21 mints a service account's token only for the audience its operator allows, closing
[a way to forward API tokens](https://keda.sh/docs/2.21/migration/#service-account-token-audiences) to an endpoint a
tenant controls. A trigger-auth with `vault` signing in as KEDA's operator works as before, with the audience `vault`:
bind the Vault role to it. A `vault` naming a `serviceAccountName`, and every `boundServiceAccountTokens`, need an
entry in the addon's `tokenAudiences`, naming the ServiceAccount, its namespace and the audience its endpoint accepts:

```shell
vela addon upgrade keda 'tokenAudiences[0].name=vault-login' 'tokenAudiences[0].namespace=shop' 'tokenAudiences[0].audience=vault'
```

## Pausing

`pause` on the autoscaler holds scaling where it is, as long as the trait says so, for a maintenance window or an
incident; `replicas` holds it at a count, and `scaleIn` or `scaleOut` hold one direction only. The
`keda/v1alpha1/pause-autoscaling` workflow step does the same for a stretch of a workflow, every ScaledObject of the
Application by default: pause, run the migration, resume.

## Scaling on HTTP traffic

With `httpAddon=true`, the `keda/v1alpha1/http-autoscaler` trait sends the component's traffic through the HTTP
add-on's interceptor and scales on concurrent requests, or the request rate, down to zero with no traffic. The
interceptor holds the first request while a replica starts. It makes a proxy Service, `<service>-proxy`, for callers
in the cluster; for traffic from outside, point the ingress or gateway at `keda-add-ons-http-interceptor-proxy` in
KEDA's namespace, on port 8080, and list the host names in `hosts`.

## The released keda-auto-scaler

`keda-auto-scaler` renders as it did in 2.x, and now also says what KEDA reports and refuses the other autoscalers
beside it. It reports no health, as before, and its `idleReplicaCount` of 0 by default scales idle workloads to zero.
New work is better on `keda/v1alpha1/autoscaler`, which checks its triggers. VelaUX hides `keda-auto-scaler` from its
trait picker; Applications that use it keep working.

## Disabling

Disabling the addon uninstalls KEDA and leaves, on each cluster:

- KEDA's CRDs, with every ScaledObject, ScaledJob and TriggerAuthentication (unless `keepCRDs=false`);
- the ScaledObjects' finalizer, so deleting one later hangs with no operator to clear it:
  `kubectl patch scaledobject <name> -n <namespace> --type=merge -p '{"metadata":{"finalizers":null}}'`;
- each ScaledObject's `keda-hpa-*` HPA, holding its workload at the replicas it has, as the metrics API is gone;
- the Secret `kedaorg-certs` in KEDA's namespace, which KEDA made for its webhooks.
