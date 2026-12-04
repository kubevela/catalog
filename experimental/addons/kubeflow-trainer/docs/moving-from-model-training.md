---
title: Moving from model-training
---

The `model-training` addon installs the Kubeflow Training Operator v1, through Flux, and a `model-training` component
that writes one of its per-framework jobs: a PyTorchJob, TFJob, MPIJob, XGBoostJob or MXJob. Kubeflow Trainer is that
project's successor. In place of a job kind per framework, there is one TrainJob, and the framework lives in the
runtime it names.

The two install different CRDs (`kubeflow.org/v1` for the operator, `trainer.kubeflow.org/v1alpha1` for Trainer), so
the addons don't collide over them, and you can move one job at a time.

## Mapping a component

A `model-training` component like this:

```yaml
    - name: mnist
      type: model-training
      properties:
        framework: pytorch
        image: ghcr.io/example/mnist:1.0
        cmd: ["python", "/app/train.py"]
        distribution:
          master: 1
          worker: 3
        cpu: "4"
        memory: 16Gi
        gpu: "1"
```

becomes this on the `torch-distributed` runtime the addon installs:

```yaml
    - name: mnist
      type: kubeflow-trainer/v1alpha1/job
      properties:
        image: ghcr.io/example/mnist:1.0
        command: ["torchrun", "/app/train.py"]
        numNodes: 4
        resources:
          cpu: "4"
          memory: 16Gi
          gpu: 1
```

Trainer has no master: every node is a peer, and `torchrun` elects rank 0, so `numNodes` counts them all. It sets
`torchrun`'s node count, rank and rendezvous address for you, so the script needs no `MASTER_ADDR` of its own.

| `model-training` | `kubeflow-trainer/v1alpha1/job` |
| --- | --- |
| `framework: pytorch` | `runtime: torch-distributed`, the default |
| `framework: mpi` | `runtime: deepspeed-distributed` for DeepSpeed, or `mlx-distributed`; both launch over MPI |
| `framework: xgboost` | `runtime: xgboost-distributed` |
| `framework: tensorflow`, `mxnet` | None: Trainer runs neither. Keep those jobs on the operator, or move them to PyTorch or JAX |
| `distribution.master` plus `distribution.worker` | `numNodes`, the two added together |
| `distribution.launcher` | Nothing: the MPI runtimes start their own launcher |
| `image` | `image` |
| `cmd` | `command` |
| `env`, with `valueFrom.secretKeyRef` | `env`, with `secret: {name, key}` |
| `cpu`, `memory`, `gpu` | `resources.cpu`, `resources.memory`, `resources.gpu` (a number now) |
| `storage` | A dataset or model fetched by a runtime's initializers, onto `/workspace`; or a runtime of your own with the data in its image |
| `imagePullPolicy`, `imagePullSecrets`, `labels`, `annotations`, `restartPolicy` | Set on a runtime of your own, not per job |

## What changes in how it runs

- **One run per component.** The operator's job could be edited; a TrainJob can't. Rename the component for a new
  run.
- **Health.** The job is healthy unless it fails, with a message saying where it is. Use the
  `kubeflow-trainer/v1alpha1/wait` step where a workflow must wait for the run to finish.
- **Queueing and gangs.** Kueue's `kueue/v1alpha1/queued` trait queues a job, and a runtime with
  `gangScheduling: volcano` starts its pods all at once.
- **No Flux needed.** The addon installs Trainer with KubeVela's own installer by default; Flux and Argo CD are a
  choice.

`model-training`'s `jupyter-notebook` component has no counterpart here: keep it, or run a notebook as an ordinary
`webservice`.

Once nothing uses the operator, disable `model-training`.
