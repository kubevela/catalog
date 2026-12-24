A ClusterTrainingRuntime is the recipe TrainJobs start from: the framework, the image, the node count and the shape of
the pods. It is cluster-scoped, so a platform team publishes it once and every namespace's jobs can name it. The
addon installs Trainer's built-in runtimes; this component makes your own, with your image as the default, initializers
that fetch a dataset and model first, gang scheduling by Volcano, and where the pods run.

A runtime is ready once it exists. Its message says what it is, such as
`torch, 2 nodes, gang-scheduled by Volcano in queue research, fetching the dataset and the model first`.

## Examples

A PyTorch runtime that fetches each job's dataset and model onto a 50Gi volume before its nodes start, on GPU nodes
only.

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
        nodeSelector:
          gpu: "on"
        tolerations:
          - key: nvidia.com/gpu
            operator: Exists
            effect: NoSchedule
```

A gang-scheduled runtime: Volcano starts none of a job's pods until all of them fit, and its jobs wait in the
`research` queue. It needs the addon enabled with `gangScheduling=volcano`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: research-runtimes
  namespace: platform
spec:
  components:
    - name: torch-gang
      type: kubeflow-trainer/v1alpha1/runtime
      properties:
        framework: torch
        image: ghcr.io/example/torch-train:2.6
        numNodes: 4
        gangScheduling: volcano
        volcano:
          queue: research
```
