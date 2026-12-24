A TrainJob component is healthy while it runs, so a workflow moves on once the job is applied. This step holds the
workflow until the TrainJob completes, and fails it, with Trainer's reason, if the TrainJob fails. While it waits it
says why: the TrainJob isn't there yet, it waits in a queue, or it runs, with its progress where Trainer reports one.

Give the step a `timeout` longer than the run can take. For a job an Application deploys to another cluster, `cluster`
says which.

## Example

Train, wait for the run to finish, then serve the model it wrote.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: mnist-pipeline
  namespace: ml
spec:
  components:
    - name: mnist
      type: kubeflow-trainer/v1alpha1/job
      properties:
        image: ghcr.io/example/mnist:1.0
        command: ["torchrun", "/app/train.py", "--out", "s3://models/mnist"]
        numNodes: 2
    - name: mnist-server
      type: webservice
      properties:
        image: ghcr.io/example/mnist-server:1.0
        ports:
          - port: 8080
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
