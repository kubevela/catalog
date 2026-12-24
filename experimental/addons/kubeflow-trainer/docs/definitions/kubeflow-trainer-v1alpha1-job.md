A TrainJob is one training or fine-tuning run. It names a runtime, the ClusterTrainingRuntime that holds the
framework, image and pod layout, and says only what this run changes. Trainer builds the run's pods from the two and
runs them as a JobSet, one pod per node.

The job is healthy unless the TrainJob fails: waiting in a queue, fetching its dataset and model, starting and running
are all a job doing its job. Its message says which, and once the trainer reports its progress (with the addon's
`TrainJobStatus` feature gate on) how far along it is and how long is left. A workflow that must wait for the run to
finish uses the `kubeflow-trainer/v1alpha1/wait` step.

Trainer refuses a change to a TrainJob once it exists, so the fields that make the run are immutable, and KubeVela
refuses an Application that changes one. Rename the component for a new run.

## Examples

PyTorch DDP on the built-in `torch-distributed` runtime: two nodes, each a pod with one GPU, wired together by
`torchrun`.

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
        args: ["--epochs", "10"]
        numNodes: 2
        resources:
          cpu: "4"
          memory: 16Gi
          gpu: 1
        env:
          - name: WANDB_API_KEY
            secret:
              name: wandb
              key: api-key
```

Fine-tuning a model from HuggingFace on a dataset in S3, on a runtime with initializers (see the
`kubeflow-trainer/v1alpha1/runtime` component). The initializers fetch both onto the job's workspace volume before the
nodes start, reading the bucket's keys from the `datasets-s3` Config, made from the addon's `s3-credentials`
template. A public model needs no credentials.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: qwen-support-bot
  namespace: ml
spec:
  components:
    - name: qwen-support-bot
      type: kubeflow-trainer/v1alpha1/job
      properties:
        runtime: torch-with-data
        command: ["torchrun", "/app/finetune.py", "--model", "/workspace/model", "--data", "/workspace/dataset"]
        numNodes: 4
        resources:
          gpu: 2
        dataset:
          uri: s3://datasets/support-tickets
          credentials: datasets-s3
        model:
          uri: hf://Qwen/Qwen2.5-0.5B
        activeDeadlineSeconds: 86400
```
