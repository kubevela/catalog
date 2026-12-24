The trait hands an ordinary workload's pods to Volcano: a Deployment, StatefulSet or Kubernetes Job keeps its own
controller, and Volcano schedules its pods in a queue. With `minAvailable`, the pods are a gang: none starts until that
many fit at once. Volcano makes one PodGroup per ReplicaSet, StatefulSet or Job for it, so a Deployment's rollout gets a
new group.

The trait reports healthy with the queue it names; whether the pods are scheduled shows in the component's own health,
as the trait can't see the workload it patches. Adding or removing the trait replaces the pods.

## Example

A model server whose two replicas start together, in the `serving` queue.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ranker
  namespace: serving
spec:
  components:
    - name: ranker
      type: webservice
      properties:
        image: ghcr.io/example/ranker:1.2
        ports:
          - port: 8080
            expose: true
      traits:
        - type: volcano/v1alpha1/scheduling
          properties:
            queue: serving
            minAvailable: 2
        - type: scaler
          properties:
            replicas: 2
```
