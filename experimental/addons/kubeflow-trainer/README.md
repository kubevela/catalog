# Kubeflow Trainer

Installs [Kubeflow Trainer](https://www.kubeflow.org/docs/components/trainer/), which runs distributed training and
fine-tuning (PyTorch, DeepSpeed, MLX, JAX and XGBoost) as TrainJobs on Kubernetes, with JobSet running their pods.
The chart installs with the built-in `helmchart` component on every cluster, or the ones `clusters` names, or through
Flux or Argo CD; the addon applies Trainer's and JobSet's CRDs itself.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kubeflow-trainer                          # Trainer 2.4.0 and five built-in runtimes
vela addon enable kubeflow-trainer gangScheduling=volcano   # with Volcano, for gang-scheduled runtimes
```

| Definition | Type | What it is |
| --- | --- | --- |
| `kubeflow-trainer/v1alpha1/job` | Component | A TrainJob: one training or fine-tuning run |
| `kubeflow-trainer/v1alpha1/runtime` | Component | A ClusterTrainingRuntime of your own |
| `kubeflow-trainer/v1alpha1/wait` | Workflow step | Waits for a TrainJob to complete, and fails if it fails |

Two config templates, `huggingface-credentials` and `s3-credentials`, hold the keys a job's initializers fetch a
private dataset or model with.

The definitions are the `v1alpha1` API line of the `kubeflow-trainer` crate, so an Application names them in full, as
`type: kubeflow-trainer/v1alpha1/job`; a bare `job` is refused.

Needs KubeVela 1.12 or later and Kubernetes 1.31 or later. The chart's Job that applies the built-in runtimes installs
`kubectl` from Alpine's package mirror, so the cluster needs the internet while the addon installs or upgrades: see
the [addon docs](docs/index.md#the-built-in-runtimes-need-the-internet-at-install).

## Tests

```shell
vela def test experimental/addons/kubeflow-trainer/tests
```
