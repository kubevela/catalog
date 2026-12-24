---
title: Volcano
---

The volcano addon installs [Volcano](https://volcano.sh), a batch scheduler for Kubernetes. Volcano schedules a job's
pods as a gang, all of them or none, so a distributed training run, an MPI job or a Spark job never starts half its
workers and holds their nodes while it waits for the rest. Jobs wait in queues, and queues share the cluster between
teams by weight, with caps and guarantees. Platform teams carve the cluster into a queue per team; application teams run
their jobs in them, or hand an ordinary Deployment's pods to Volcano with one trait.

The addon's definitions are the `v1alpha1` API line of the `volcano` crate, so an Application names each one in full,
as `volcano/v1alpha1/job`; the installed definition is `volcano-v1alpha1-job`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/volcano/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable volcano
```

This installs Volcano `1.16.1` from its chart at `https://volcano-sh.github.io/helm-charts` into `volcano-system`, on
every cluster, or the ones `clusters` names: its scheduler, its controllers and its admission webhook. Each cluster runs
its own Volcano, with its own queues. Check it is running:

```shell
vela status addon-volcano -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.24 or later.

`version` takes an exact Volcano version, at `1.14.0` or later, or a range within 1, such as `~1.16.0`, which every
installer resolves to the newest chart in it. A range upgrades Volcano whenever a newer chart in it is published, which
is why the default is exact. Volcano patches its three newest minors.

### CRDs

Volcano's chart renders its twelve CRDs (Job, Queue, PodGroup, CronJob, HyperNode and the rest) as templates, so they
upgrade with the chart, on every installer. Disabling the addon leaves them, on every installer, so every Volcano Job,
Queue and PodGroup stays in place, with nothing scheduling them until Volcano is back.

Disabling also leaves the namespace, Volcano's admission Job and the webhook's certificate, `volcano-admission-secret`,
which that Job makes on each install and upgrade. Once nothing else of yours is in the namespace, clear them on each
cluster the addon ran on:

```shell
kubectl delete namespace volcano-system
```

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing; an older one already enabled is refused. The addon waits until
Flux or Argo CD has Volcano running before it reports healthy.

```shell
vela addon enable volcano installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/volcano/parameters) page. A parameter
left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no parameter, the
hidden `values` parameter passes [chart values](https://github.com/volcano-sh/volcano/blob/v1.16.1/installer/helm/chart/volcano/values.yaml)
as they are, such as the scheduler's configuration in `custom.scheduler_config_override`. They override what the
parameters set. Nothing checks them, so use it at your own risk.

`replicas` scales the scheduler, the controllers and the admission webhook together; above one, the scheduler and
controllers elect a leader. `resources`, `nodeSelector`, `tolerations` and `affinity` apply to the same three, and the
standalone HyperNode controller, but never the colocation agent, which runs on every node when `colocation` is on. The
chart runs Volcano's pods at `system-cluster-critical` priority and takes one image pull secret, `imagePullSecret`.

Already running Volcano, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running volcano?](/addons/catalog/volcano/already-running) has what the addon does with it, what it refuses,
and how to hand it over.

## Queues and jobs

A platform team writes the queues, which are cluster-wide; an application team runs jobs in them. Volcano makes a
`default` queue itself, which a job uses when it names none.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: batch-queues
  namespace: platform
spec:
  components:
    - name: research
      type: volcano/v1alpha1/queue
      properties:
        weight: 2
        capability:
          cpu: "16"
          memory: 64Gi
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: train
  namespace: research
spec:
  components:
    - name: train
      type: volcano/v1alpha1/job
      properties:
        queue: research
        tasks:
          - name: worker
            replicas: 4
            image: ghcr.io/example/trainer:2.3
            cpu: "2"
            memory: 4Gi
```

Volcano starts the four workers together once the `research` queue and the cluster have room for all of them, and none
before. The Job is healthy while it waits, runs or completes, and not healthy once it has failed, been aborted or
terminated. Each definition's page has more: [`job`](/addons/catalog/volcano/definitions/volcano-v1alpha1-job) for MPI,
PyTorch and TensorFlow jobs, [`cron-job`](/addons/catalog/volcano/definitions/volcano-v1alpha1-cron-job) to run one on
a schedule, and [`queue`](/addons/catalog/volcano/definitions/volcano-v1alpha1-queue) for caps, guarantees and
hierarchy.

## Ordinary workloads

The [`volcano/v1alpha1/scheduling`](/addons/catalog/volcano/definitions/volcano-v1alpha1-scheduling) trait puts a
Deployment's, StatefulSet's or Kubernetes Job's pods under Volcano, in a queue, and with `minAvailable`, as a gang. It's
how a workload that isn't a Volcano Job, such as a model server or a plain Kubernetes Job, shares the queues.

Volcano runs beside Kubernetes' own scheduler: pods that don't name it are scheduled as before. The two share each
node's capacity, each seeing what the other has placed.

## Volcano or Kueue

Both queue batch work against shares of the cluster, and both can run in one cluster, but never on the same workload.
Kueue admits jobs to Kubernetes' own scheduler by quota and leaves the pods to it; Volcano is the scheduler, and places
the pods as a gang, with topology. Pick Volcano where pods must start together or be placed by the network, and Kueue
where Kubernetes' Jobs, JobSets and their quota are what you need.

## Definitions from 1.0.0

Addon 1.0.0's `volcano-job`, `volcano-queue` and `volcano-pod-group` ship as they were, taking Volcano's own fields
unchecked, so Applications using them keep working. New work is better on the crate's definitions, which type their
fields and report health.

## Upgrading

An upgrade from 1.0.0, which applied Volcano's manifests itself, takes them over in place with
`migration.enabled=true`, keeping every Volcano Job and Queue. 1.0.0 as released doesn't run on today's Volcano images,
which need access its manifests lack, so the upgrade is also the fix for an install whose queues never open: see
[Upgrading from 1.0.0](/addons/catalog/volcano/upgrading#upgrading-from-100).
