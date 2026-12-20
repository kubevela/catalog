---
placement: after
---

## A team's queue, in its own Application

The platform made a ClusterQueue `ml-team` admitting the `ml` namespace. The team adds its own LocalQueue beside its
workloads, and puts them in it with the `kueue/v1alpha1/queued` trait:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: training
  namespace: ml
spec:
  components:
    - name: training
      type: kueue/v1alpha1/local-queue
      properties:
        clusterQueue: ml-team
    - name: nightly
      type: task
      dependsOn: [training]
      properties:
        image: trainer:1.4
      traits:
        - type: kueue/v1alpha1/queued
          properties:
            queue: training
```

The component is healthy once Kueue reports the queue active, with `Active, 0 pending, 0 admitted`, and its details
give each flavour's usage, such as `usage.default-flavor.cpu: 12`. A ClusterQueue that doesn't exist leaves the queue
inactive, with Kueue's reason, such as `ClusterQueueDoesNotExist: Can't submit new workloads to clusterQueue`. One that
doesn't admit the namespace leaves the queue active: its workloads wait, each with Kueue's `Misconfigured: workload
namespace doesn't match ClusterQueue selector`, and the pending count grows.

## The namespace's default queue

Kueue gives a LocalQueue named `default` every workload in its namespace that names no queue, so a queue by that name
needs `defaultQueue: true` to say it is meant; without it the component is refused, and `defaultQueue` on any other
name is refused too.
