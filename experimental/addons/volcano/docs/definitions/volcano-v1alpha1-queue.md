A Volcano Queue is a team's share of the cluster. Jobs name it in `queue`, and Volcano admits them while the queue has
room. Queues share by `weight`: one of weight 2 deserves twice what one of weight 1 does, and borrows what others leave
idle unless `reclaimable` is false for them. `capability` caps what a queue's jobs may use at once, however idle the
cluster; `guarantee` keeps resources for the queue alone.

Queues are cluster-wide, so write them in an Application of the platform team's. Volcano makes the `default` and
`root` queues itself, and the component refuses either name. A queue is healthy once it's `Open`, and its status counts
the jobs running, queued and waiting in it.

## Example

Two teams' queues: research gets twice the share of the cluster that analytics does, and at most 16 cores, 64 GiB and
4 GPUs at once.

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
          gpu: 4
    - name: analytics
      type: volcano/v1alpha1/queue
      properties:
        weight: 1
        reclaimable: true
```

Hierarchical queues, `parent`, need Volcano's capacity plugin with `enableHierarchy: true` in the scheduler's
configuration, which the addon's `values` can set as `custom.scheduler_config_override`.
