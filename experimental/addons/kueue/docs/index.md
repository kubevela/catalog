---
title: Kueue
---

The Kueue addon installs [Kueue](https://kueue.sigs.k8s.io), which gives each team a quota and makes its workloads
wait their turn for it, rather than failing to schedule or crowding out everyone else. A platform team sets up the
queues; an app team puts a component in one with a single trait, and it starts as soon as the queue's quota allows.

Kueue never schedules pods itself. It holds a workload until the quota behind its queue covers it, then lets it go,
with the node labels of the capacity it was given. The addon's definitions cover both sides:
[queues](#queues), with their quotas and flavours, and [queueing a workload](#queueing-a-workload). Each definition has
its own reference page, linked from the [addon's overview](/addons/catalog/kueue/).

The definitions are the `v1alpha1` API line of the `kueue` crate, so an Application names each one in full, as
`kueue/v1alpha1/queue`, which stays on that line when a later one ships beside it. A bare `queue` is refused, naming the
full type to use; the installed definition is `kueue-v1alpha1-queue`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kueue
```

This installs Kueue `0.20.8` from `oci://registry.k8s.io/kueue/charts` into `kueue-system`, on every cluster, or the
ones `clusters` names. Check it is running:

```shell
vela status addon-kueue -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.34 or later, the oldest Kueue 0.20 supports.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kueue/parameters) page.

A parameter left unset sends nothing to the chart, so the chart's own default applies. Kueue's own settings live in
its manager configuration, which the chart takes as one YAML string. The addon writes that configuration from the
[chart's default](https://github.com/kubernetes-sigs/kueue/blob/v0.20.8/charts/kueue/values.yaml) and its parameters;
the hidden `managerConfig` parameter merges keys of the
[configuration reference](https://kueue.sigs.k8s.io/docs/reference/kueue-config.v1beta2/) over it, one key at a time.
For a chart setting with no parameter, the hidden `values` parameter passes the
[chart values](https://github.com/kubernetes-sigs/kueue/blob/v0.20.8/charts/kueue/README.md) as they are, and overrides
what the parameters set; `values.managerConfig.controllerManagerConfigYaml` replaces the whole configuration. Nothing
checks them, so use them at your own risk.

### Chart version

`version` takes an exact chart version, `0.20.8` by default, at `0.20.0` or later. The chart is in an OCI registry,
which the `vela` installer pulls by exact version only, so a range is refused there. With `installWith=flux` or `argo`
a range within one minor works too:

```shell
vela addon enable kueue installWith=flux 'version=~0.20.0'
```

A range takes the newest chart in it each time the addon's Application reconciles, so Kueue upgrades in place when a
new chart is published, without an addon upgrade. That is why the default is an exact version.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart through a Flux `HelmRelease` (Flux 2.3 or later), and `installWith=argo` through
an Argo CD `Application`. The release keeps its name and namespace whichever installer you pick, so switching between
them adopts the running release. Choosing `flux` makes the addon depend on the fluxcd addon 4.0.0 or later, and `argo`
on the argocd addon 1.0.0 or later (both in the experimental registry for now), which `vela addon enable` installs first
if they are missing. An older one already enabled is refused: upgrade it first.

Kueue's chart ships its CRDs in `templates/`, with no keep policy of their own, so a Helm uninstall deletes them, and every
queue and workload record with them, unless something keeps them. What stays, per installer:

| Installer | With `keepCRDs` on | With `keepCRDs=false` |
| --- | --- | --- |
| `vela` | A garbage-collect rule leaves the CRDs | Disabling deletes them |
| `flux` | The HelmRelease marks each CRD `helm.sh/resource-policy: keep`, which Helm's uninstall leaves | Helm's uninstall deletes them |
| `argo` | Argo CD leaves them: it records no tracking id on the CRDs, so its deletion finalizer passes them by (seen with Argo CD 3.1) | The same |

## Queues

A queue is a `kueue/v1alpha1/queue` component in a platform Application: one ClusterQueue with the team's quota, the
LocalQueues the team's namespaces submit to, and any ResourceFlavors it creates.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: team-queues
  namespace: platform
spec:
  components:
    - name: ml-team
      type: kueue/v1alpha1/queue
      properties:
        flavors:
          - name: default-flavor
        resourceGroups:
          - flavors:
              - name: default-flavor
                resources:
                  - {name: cpu, nominal: "16"}
                  - {name: memory, nominal: 64Gi}
        localQueues:
          - namespace: ml
            name: training
```

This lets workloads in `ml` that name the queue `training` use 16 cores and 64Gi between them; whatever asks for more
waits until running work finishes. The component is healthy once Kueue reports the ClusterQueue and each LocalQueue
active, with a message such as `Active, 3 pending, 2 admitted`. Its details give each flavour's usage against its
quota, such as `usage.default-flavor.cpu: 6/16`. The counts are read when the Application reconciles, so they can trail
Kueue's own by a few minutes; `kubectl get clusterqueue ml-team` is always current.

### Flavours

A ResourceFlavor is a kind of capacity: the node labels, taints and tolerations of the nodes that offer it, such as
on-demand and spot nodes, or GPU nodes. Kueue adds a flavour's node labels to the node selector of a workload it admits
on that flavour, so the pods land on those nodes.

`flavors` lists the flavours this component creates and owns. A flavour another queue already created goes in
`existingFlavors` instead, and never in `flavors` again: the Application that created it owns it, and deleting that
Application deletes the flavour from under every queue that names it. Every flavour `resourceGroups` names is in one
of the two, or the component is refused before it is applied: a queue naming a flavour nobody creates would come up
inactive. A queue whose existing flavour goes missing later is not healthy, and says so: `FlavorNotFound: Can't admit
new workloads: references missing ResourceFlavor(s): ...`.

A queue on a `gpu` flavour another queue created:

```yaml
    - name: vision-team
      type: kueue/v1alpha1/queue
      properties:
        existingFlavors: [gpu]
        resourceGroups:
          - flavors:
              - name: gpu
                resources:
                  - {name: nvidia.com/gpu, nominal: 2}
        localQueues:
          - namespace: vision
```

Within a resource group, every flavour lists the same resources in the same order, and a resource sits in one group
only. Kueue refuses anything else, and so does the component, before it is applied.

### Which namespaces a queue admits

By default a queue admits workloads only from the namespaces of its LocalQueues. `namespaces: all` admits every
namespace, and `namespaces: selector` takes a `namespaceSelector`, for a queue shared by every namespace with a team
label.

### Sharing quota in a cohort

Queues with the same `cohort` lend unused quota to each other. A resource's `borrowingLimit` caps how much more a
queue may borrow, and its `lendingLimit` how much of its own it lends. `preemption.reclaimWithinCohort` decides
whether a queue may evict borrowed work to take back what it lent.

### Pausing a queue

`stop: Hold` admits nothing new while letting admitted work finish, and `stop: HoldAndDrain` also evicts what is
running, back into the queue. The component is not healthy while held, with Kueue's reason,
`Stopped: Can't admit new workloads: is stopped.`. Set `stop: None` to carry on: the held work is admitted in order.

## Queueing a workload

Put the `kueue/v1alpha1/queued` trait on a component and name the LocalQueue in its namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fine-tune
  namespace: ml
spec:
  components:
    - name: train
      type: task
      properties:
        image: ghcr.io/example/trainer:1.4
        cpu: "4"
        memory: 16Gi
      traits:
        - type: kueue/v1alpha1/queued
          properties:
            queue: training
```

The trait puts Kueue's queue label on the workload, and Kueue does the rest:

- A `task` is a Job, which Kueue creates suspended. It starts when the queue admits it.
- A `cron-task` queues each run: the label goes on the CronJob's job template, so every Job it starts waits its turn.
- A `webservice`, `worker` or `statefulset` has each pod admitted on its own. A pod that does not fit yet is created
  with a scheduling gate and stays `Pending` until there is room; the rest run.
- A `daemon` cannot be queued: Kueue has no integration for DaemonSets, so the trait refuses one.
- Any other workload Kueue integrates with, such as a JobSet, a RayJob or a TrainJob in a `k8s-objects` component, takes
  the label on its own metadata.
- A RayJob is queued only with `shutdownAfterJobFinishes: true` and a cluster of its own: Kueue ignores one that keeps
  its cluster, and cannot queue one on an existing RayCluster through `clusterSelector`, so the trait refuses both.
- A SparkApplication is queued once `integrations` lists `sparkoperator.k8s.io/sparkapplication`, which it doesn't by
  default. Kueue's integration for it is alpha, behind its `SparkApplicationIntegration` feature gate, which the addon
  turns on whenever the integration is listed (`featureGates` can still turn it off). It needs the Spark operator 2.4.0
  or later.

### Elastic workloads

Kueue admits a workload at the size it asks for, and holds it there. `elastic: true` lets it grow and shrink inside
the queue's quota once admitted, such as a RayCluster or RayService with `enableInTreeAutoscaling`: Kueue admits each
new piece of it as the quota allows. It needs Kueue's `ElasticJobsViaWorkloadSlices` feature gate, set on the addon:

```shell
vela addon enable kueue featureGates.ElasticJobsViaWorkloadSlices=true
```

### Priority

`priorityClass` names a WorkloadPriorityClass: a higher value is admitted first, and may preempt lower ones where the
queue's `preemption` allows. It is Kueue's own priority, apart from the pods' PriorityClass. Create one with the
`kueue/v1alpha1/priority-class` component, beside the queues:

```yaml
    - name: interactive
      type: kueue/v1alpha1/priority-class
      properties:
        value: 1000
        description: Interactive work, ahead of training
```

A workload naming a class that does not exist is never admitted: a Job stays suspended, with the event
`WorkloadPriorityClassNotFound`.

`maxExecutionTime` caps how long, in seconds, a Job may run once admitted, before Kueue evicts it.

## While a workload waits

A queued workload is not healthy, which is what it should be: it is not running yet. So the Application's workflow
waits on it, and the Application sits in `runningWorkflow` until Kueue admits the workload and, for a `task`, until the
Job finishes. Nothing fails or times out in the meantime.

What `vela status` and VelaUX show while it waits:

- a `task`: `Active/Failed/Succeeded:0/0/0`, with the Job suspended;
- a `webservice`: `Ready:2/3` and the like, with the waiting pods `Pending` and gated by `kueue.x-k8s.io/admission`.

The trait itself stays healthy and says which queue the workload went through (`Queued through training`). A trait's
status sees only what the trait creates, never the workload it labels, so whether the workload is admitted yet shows
on the component, not on the trait. Kueue's own record of the workload, the Workload object, carries the admission
conditions and the reason it waits. The addon adds it to the resource tree, under the Job, JobSet, TrainJob, RayJob,
RayCluster, RayService or other kind Kueue queued, or under each pod of a Deployment or StatefulSet, so VelaUX shows it
with the rest. On the command line:

```shell
kubectl get workloads -n ml
kubectl describe workload -n ml <name>
```

### Moving a running workload to another queue

Kueue refuses a change to a workload's queue while it runs. Changing the trait's `queue` on a running `webservice`
fails the Application's apply with Kueue's message:

```
admission webhook "vdeployment.kb.io" denied the request: metadata.labels[kueue.x-k8s.io/queue-name]: Invalid value: "batch": field is immutable
```

Scale it to 0 first, or let a Job finish, then change the queue. The same goes for removing the trait.

### Preemption

A workload admitted earlier can be evicted to make room: by a higher priority one, by a queue taking back quota it
lent, or by `stop: HoldAndDrain`. An evicted Job is suspended again, so its component goes back to not healthy until it
is admitted again; an evicted pod is deleted and comes back gated.

## Which namespaces Kueue manages

Kueue's webhooks hold every Job, Deployment, StatefulSet and pod in the namespaces it manages, and they fail closed: while
the Kueue controller is down, new pods in those namespaces are refused, whether or not they name a queue:

```
failed calling webhook "mjob.kb.io": failed to call webhook: ... no endpoints available for service "kueue-webhook-service"
```

Kueue manages every namespace except `kube-system`, its own, and `vela-system`, which the addon always leaves out so
KubeVela itself, and every addon's install, never waits on Kueue. Add others with `excludeNamespaces`. Run
`replicas=2 highAvailability=true` where an outage of Kueue would hurt.

In a managed namespace, a workload with no queue label is left alone, unless `manageJobsWithoutQueueName` is set, which
holds it until it is given one. A LocalQueue named `default` is different: Kueue gives every workload in its namespace
without a queue label that queue. The `kueue/v1alpha1/queue` component makes you say so, with `defaultQueue: true` beside the
name, since it queues every KubeVela component in that namespace.

## Sharing GPUs fairly with HAMi

With the [HAMi addon](/addons/catalog/hami/) a workload asks for part of a GPU, per vGPU: so many MiB of memory and
such a share of the cores. `hamiQuotas` counts those as totals Kueue can put a quota on, as Kueue's
[Using HAMi](https://kueue.sigs.k8s.io/docs/tasks/run/using_hami/) page sets it up:

```shell
vela addon enable hami
vela addon enable kueue hamiQuotas=true
```

| A pod asks (limits) | Kueue counts |
| --- | --- |
| `nvidia.com/gpu: 2` | `nvidia.com/gpu: 2`, vGPU slots rather than cards |
| `nvidia.com/gpumem: 1024` | `nvidia.com/total-gpumem: 2048`, 1024 MiB on each of the 2 |
| `nvidia.com/gpucores: 30` | `nvidia.com/total-gpucores: 60`, 30% on each of the 2 |

A queue for two 24 GiB cards, with HAMi splitting each into 10 slots:

```yaml
    - name: ml-team
      type: kueue/v1alpha1/queue
      properties:
        flavors:
          - name: hami-gpu
            nodeLabels:
              gpu: "on"
        resourceGroups:
          - flavors:
              - name: hami-gpu
                resources:
                  - {name: cpu, nominal: "32"}
                  - {name: memory, nominal: 128Gi}
                  - {name: nvidia.com/gpu, nominal: 20}
                  - {name: nvidia.com/total-gpumem, nominal: 49152}
                  - {name: nvidia.com/total-gpucores, nominal: 200}
        localQueues:
          - namespace: ml
            name: training
```

and a job on part of one, with the `hami/v1alpha1/gpu-share` trait from the HAMi addon:

```yaml
    - name: fine-tune
      type: task
      properties:
        image: ghcr.io/example/trainer:1.4
        cpu: "4"
        memory: 16Gi
      traits:
        - type: kueue/v1alpha1/queued
          properties:
            queue: training
        - type: hami/v1alpha1/gpu-share
          properties:
            memory: 16384
            cores: 60
```

The job counts `16384` against `nvidia.com/total-gpumem`; one that would take the queue past `49152` waits for this
one to finish. A workload asking for a resource its queue does not cover is never admitted (`resource nvidia.com/gpumem
unavailable in ClusterQueue`), so a GPU queue lists all three. The two addons work apart too: neither depends on the other.

## Already running Kueue

If you installed Kueue with Helm already, as the release `kueue` in `kueue-system`, the defaults adopt it in place. A
release by another name is taken over with `releaseName`:

```shell
vela addon enable kueue releaseName=my-kueue
```

To keep running Kueue another way and use the definitions only, enable the addon with `chartInstall=false`.

[Already running kueue?](/addons/catalog/kueue/already-running) has what each installer does with a release it finds,
what the addon refuses, and how to let your own Argo CD Application or Flux HelmRelease go.

## Dashboard

`dashboard=true` runs KueueViz, Kueue's dashboard of queues and workloads, with no ingress. Forward both of its
services, on these ports, which is where the page looks for its backend:

```shell
kubectl port-forward -n kueue-system svc/kueue-kueueviz-frontend 8080:8080 &
kubectl port-forward -n kueue-system svc/kueue-kueueviz-backend 8081:8080
```

then open `http://localhost:8080`. KueueViz has no sign-in of its own: anyone who can reach it sees every queue and
workload.

## Known limitations

- **What a parameter needs, you install first.** `certManager=true` needs cert-manager running, such as the
  [cert-manager addon](/addons/catalog/cert-manager/), and `monitoring=true` needs the Prometheus operator's CRDs. The
  addon doesn't install either, so enable them before you turn the parameter on. Without cert-manager, Kueue's webhooks
  have no certificate and every managed namespace refuses new pods.
- **The `kueue/v1alpha1/queued` trait cannot say whether its workload is admitted.** A trait's status sees only what
  the trait creates, so the waiting shows on the component, as in [While a workload waits](#while-a-workload-waits).
- **VelaUX cannot add these definitions to an application yet.** It lists them by their installed names, such as
  `kueue-v1alpha1-queue`, and writes that name as the type, which KubeVela refuses for a crate's definition. Write the
  Application in YAML, with the full `kueue/v1alpha1/queue` type, until VelaUX knows crates.

## Uninstall

```shell
vela addon disable kueue
```

With the `vela` or `flux` installer and `keepCRDs` on, the default, Kueue's CRDs stay, and with them every ClusterQueue,
LocalQueue and Workload, until you delete them; with `argo` they stay whatever `keepCRDs` says (see
[Installing with Flux or Argo CD](#installing-with-flux-or-argo-cd)). Disable the Applications that use the definitions
first: a component of type `kueue/v1alpha1/queue` cannot be reconciled once the addon is gone. Workloads still suspended by Kueue
stay suspended; to run them without Kueue, remove the `kueue/v1alpha1/queued` trait.
