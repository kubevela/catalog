---
placement: after
---

## Reading a team's queue

A source reads a LocalQueue for a workflow step or a status page, in the Application's namespace unless `namespace`
names another. Sources need KubeVela's `EnableCelExpressions` feature gate, and, while `requireCelExpressionOptIn` is on
(the default), the Application annotated `app.oam.dev/cel-expressions: "true"`:

```yaml
sources:
  - name: training-queue
    type: kueue/v1alpha1/queue-status
    properties:
      name: training
```

gives, for a queue with three workloads waiting and one running:

```yaml
name: training
namespace: ml
clusterQueue: ml-team
active: true
reason: ""
pending: 3
admitted: 1
usage:
  default-flavor/cpu: "12"
  default-flavor/memory: 24Gi
flavors: [default-flavor]
```

An inactive queue has `active: false` and Kueue's message in `reason`. The answer is read again within a minute, and
the last good one is kept through a failed read.
