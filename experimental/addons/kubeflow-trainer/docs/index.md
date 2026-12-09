---
title: Kubeflow Trainer
---

The kubeflow-trainer addon installs [Kubeflow Trainer](https://www.kubeflow.org/docs/components/trainer/), which runs
distributed training and fine-tuning on Kubernetes: PyTorch, DeepSpeed, MLX, JAX and XGBoost, across as many nodes as
the run needs. A training run is a TrainJob. It names a runtime, the recipe for the framework, image and pod layout, and
says only what this run changes: its image and command, how many nodes, and the dataset and model to fetch before it
starts. Trainer builds the pods from the two, runs them through [JobSet](https://jobset.sigs.k8s.io), and reports
how the run is doing.

Platform teams install the addon and publish runtimes; app teams run jobs on them. The addon's definitions cover both:

- `kubeflow-trainer/v1alpha1/job`, a TrainJob;
- `kubeflow-trainer/v1alpha1/runtime`, a ClusterTrainingRuntime of your own;
- `kubeflow-trainer/v1alpha1/wait`, a workflow step that waits for a TrainJob to finish, so later steps run on a
  trained model.

They are the `v1alpha1` API line of the `kubeflow-trainer` crate, so an Application names each one in full, as
`kubeflow-trainer/v1alpha1/job`; the installed definition is `kubeflow-trainer-v1alpha1-job`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/kubeflow-trainer/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kubeflow-trainer
```

This installs Trainer `2.4.0` from its chart at `oci://ghcr.io/kubeflow/charts` into `kubeflow-system`, on every
cluster, or the ones `clusters` names: Trainer's controller, JobSet's controller, and five built-in runtimes,
`torch-distributed`, `deepspeed-distributed`, `mlx-distributed`, `jax-distributed` and `xgboost-distributed`. Check
it is running:

```shell
vela status addon-kubeflow-trainer -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.31 or later, the oldest Trainer 2.4 supports.

`version` takes an exact Trainer version, `2.4.0` or a later 2.4 patch. A range is refused on every installer, since
the addon applies the CRDs of one release, and a version newer than the addon knows is refused too, naming the addon
release to upgrade to.

### The built-in runtimes need the internet at install

The chart applies the built-in runtimes with a Job that runs after each install and upgrade. That Job starts from
Alpine and installs `kubectl` from Alpine's package mirror as it starts, so **the cluster needs to reach the internet
while the addon installs or upgrades**. On a cluster that can't, the install still succeeds and Trainer runs, but the
runtimes never appear: set `runtimes=[]` and publish your own with the
[runtime component](#runtimes-of-your-own).

`runtimes` picks which built-ins the Job applies. Besides the five above, `torchtune-llama3.2-1b`,
`torchtune-llama3.2-3b` and `torchtune-qwen2.5-1.5b` fine-tune those models on GPUs, with their own initializers.

### CRDs

The addon applies Trainer's four CRDs (TrainJob, TrainingRuntime, ClusterTrainingRuntime and OptimizationJob) and
JobSet's from their release tags on GitHub, with a Job of its own, before the chart installs; the chart installs
none, on every installer. An upgrade applies the new release's CRDs first. Disabling the addon leaves them, so every
TrainJob and runtime stays where it is, with nothing running them until Trainer is back. `crdsURL` points the Job at a
mirror of `raw.githubusercontent.com`.

### JobSet

`jobSet: bundled`, the default, installs JobSet's controller with Trainer's chart, and its CRD with the addon's.
Where the cluster runs JobSet already, `jobSet: existing` installs neither and uses what's there. Trainer 2.4 is built
against JobSet `v0.13.0`.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. The CRDs come from the addon's Job on these installers too, and the release keeps its name and namespace
whichever installer you pick, so switching adopts the running release.

```shell
vela addon enable kubeflow-trainer installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kubeflow-trainer/parameters) page.
A parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/kubeflow/trainer/blob/v2.4.0/charts/kubeflow-trainer/values.yaml) as they are, such
as `jobset.controller.replicas`. They override what the parameters set. Nothing checks them, so use it at your own
risk.

`replicas` scales Trainer's and JobSet's controllers together; above one, each elects a leader, and
`highAvailability` adds a PodDisruptionBudget for each, so a node drain leaves one running. `featureGates` switches on
Trainer's alpha features. `TrainJobStatus` is the one to know: with it on, a trainer that reports its progress through
the Kubeflow SDK gets a percentage and a time left in its TrainJob's status, and the job's health message shows them.

Already running Trainer, from a `helm install` or your own Argo CD Application or Flux HelmRelease?
[Already running kubeflow-trainer?](/addons/catalog/kubeflow-trainer/already-running) has what the addon does with it,
what it refuses, and how to hand it over.

### What disabling leaves

Disabling removes Trainer's and JobSet's controllers and the definitions, and leaves, on each cluster:

- the CRDs, and every TrainJob and runtime with them;
- the built-in runtimes, which the chart's Job applied with `kubectl`, so Helm never tracked them;
- the `kubeflow-system` namespace;
- your Configs' Secrets, though the Configs themselves show `Error` until the addon, and their templates, are back.

To clear the runtimes and namespace, once nothing of yours depends on them:

```shell
kubectl delete clustertrainingruntimes -l app.kubernetes.io/instance=kubeflow-trainer
kubectl delete namespace kubeflow-system
```

## Running a job

A job is a `kubeflow-trainer/v1alpha1/job` component. On the built-in `torch-distributed` runtime, this runs
`train.py` from your image on two nodes, one process each, with `torchrun` wiring them together:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: mnist
  namespace: ml
spec:
  components:
    - name: mnist
      type: kubeflow-trainer/v1alpha1/job
      properties:
        image: ghcr.io/example/mnist:1.0
        command: ["torchrun", "/app/train.py"]
        numNodes: 2
        resources:
          cpu: "4"
          memory: 8Gi
          gpu: 1
```

The component is healthy unless the TrainJob fails: waiting in a queue, starting and running are all a job doing its
job. Its message says where the run is, one of `Waiting in a queue`, `Fetching the dataset and the model`, `Starting`,
`Running`, `Running, 42%, about 12m left` (with `TrainJobStatus` on), `Complete`, or `Failed:` and Trainer's reason. Its
details count each replicated job's Jobs by state, such as `node 2 active`.

### One run per component

Trainer refuses a change to a TrainJob once it exists, so the job's fields that make the run (its runtime, image,
command, nodes, resources, dataset and model) are immutable: KubeVela refuses an Application that changes one, naming
the field. A finished TrainJob stays, with its pods' logs, until you delete it.

To run again with something changed, **rename the component**. The new name is a new TrainJob, and the old one goes
when the Application stops listing it:

```yaml
    - name: mnist-lr-3e-4
      type: kubeflow-trainer/v1alpha1/job
```

### Datasets, models and credentials

A runtime with initializers fetches a dataset, a model or both onto a volume before the nodes start, and mounts it at
`/workspace/dataset` and `/workspace/model`. Each job says where from, as `hf://` and the owner and name on HuggingFace,
or `s3://` and the bucket and path:

```yaml
      properties:
        runtime: torch-with-data
        dataset:
          uri: s3://datasets/mnist
          credentials: datasets-s3
        model:
          uri: hf://Qwen/Qwen2.5-0.5B
```

A public dataset or model needs no credentials. A private one names a Config in the job's namespace, made from one of
the two templates the addon installs, `huggingface-credentials` or `s3-credentials`:

```shell
vela config create hf-token -n ml --template huggingface-credentials token=hf_...
vela config create datasets-s3 -n ml --template s3-credentials \
  accessKeyID=... secretAccessKey=... endpoint=https://s3.example.com region=eu-west-1
```

To share one Config across namespaces, make it once in `vela-system` and copy it to each namespace that uses it.
The copies are Secrets of the same name, so a job names it the same way everywhere:

```shell
vela config create hf-token -n vela-system --template huggingface-credentials token=hf_...
vela config distribute hf-token -t local/ml -t local/research
```

A Config is written straight to a Secret of the same name, which Trainer's initializer reads its keys from. The job
names the Secret, and never holds a credential itself, so none reaches the Application, its revisions, or the
ResourceTracker that records what KubeVela applied.

## Runtimes of your own

The built-in runtimes cover the common frameworks with stock images. A `kubeflow-trainer/v1alpha1/runtime` component
publishes a ClusterTrainingRuntime of your own, for every namespace's jobs to name: your image by default, your node
count, initializers, gang scheduling, and where the pods go.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: training-runtimes
  namespace: platform
spec:
  components:
    - name: torch-with-data
      type: kubeflow-trainer/v1alpha1/runtime
      properties:
        framework: torch
        image: ghcr.io/example/torch-train:2.6
        initializers:
          dataset: true
          model: true
          workspaceSize: 50Gi
```

`framework` is `torch`, `jax` or `xgboost`. DeepSpeed and MLX launch over MPI, and come from the built-in runtimes.

## Queueing with Kueue

Trainer works with [Kueue](/addons/catalog/kueue/guide) out of the box: put the job in a LocalQueue with the kueue
addon's `kueue/v1alpha1/queued` trait, and Kueue holds it, suspended, until the queue's quota covers every node, then
lets it run.

```yaml
    - name: mnist
      type: kubeflow-trainer/v1alpha1/job
      properties:
        image: ghcr.io/example/mnist:1.0
        command: ["torchrun", "/app/train.py"]
        numNodes: 2
        resources:
          cpu: "4"
          memory: 8Gi
      traits:
        - type: kueue/v1alpha1/queued
          properties:
            queue: training
```

While it waits, the job's message is `Waiting in a queue`. Kueue counts a job by its `resources`, so give each job
them; a job without counts against nothing. The job never sets the TrainJob's `suspend` or `runtimePatches`, which
Kueue writes, so the two never fight. Kueue 0.20 or later is what Trainer 2.4 is tested with.

## Gang scheduling with Volcano

A distributed run needs every node at once: half its nodes started, holding GPUs while they wait for the rest, is the
worst of both. [Volcano](/addons/catalog/volcano/guide) schedules a run's pods as a gang, all of them or none.

```shell
vela addon enable kubeflow-trainer gangScheduling=volcano
```

This enables the volcano addon 2.0.0 or later first, and restarts Trainer's controller, which looks for Volcano only as
it starts. A runtime then asks for it:

```yaml
    - name: torch-gang
      type: kubeflow-trainer/v1alpha1/runtime
      properties:
        framework: torch
        image: ghcr.io/example/torch-train:2.6
        gangScheduling: volcano
        volcano:
          queue: research
```

Every job on `torch-gang` gets a PodGroup from Trainer, and its pods go to Volcano's scheduler, which starts none of
them until all of them fit. `volcano.queue` puts its jobs in a Volcano queue; Trainer reads the queue from the runtime
only, so a queue of a team's own is a runtime of its own.

Kueue or Volcano? Kueue decides when a job may start, against a quota; Volcano decides where its pods go, all at once.
Use Kueue to share a cluster fairly between teams; add Volcano when partly started runs waste GPUs.

## Waiting for a job in a workflow

The job is healthy while it runs, so an Application's workflow moves on as soon as it is applied. Where a later step
needs the trained model, the `kubeflow-trainer/v1alpha1/wait` step holds the workflow until the TrainJob completes, and
fails it if the TrainJob fails:

```yaml
  workflow:
    steps:
      - name: train
        type: apply-component
        properties:
          component: mnist
      - name: wait-for-training
        type: kubeflow-trainer/v1alpha1/wait
        timeout: 6h
        properties:
          job: mnist
      - name: serve
        type: apply-component
        properties:
          component: mnist-server
```

While it waits, the step says why, such as `Waiting for TrainJob mnist to complete: 42% done`. Give the step a
`timeout` longer than the run can take.

## Moving from model-training

The older `model-training` addon installs the Kubeflow Training Operator v1, whose jobs are a kind per framework
(PyTorchJob, TFJob and the rest). [Moving from model-training](/addons/catalog/kubeflow-trainer/moving-from-model-training)
maps its component's fields onto this addon's.
