---
placement: after
---

## A queue with on-demand, spot and GPU capacity

Two flavours for CPU and memory, tried in order, so work runs on on-demand nodes while there is room and spills onto
spot nodes after; and a GPU group of its own, on nodes labelled `gpu=on`. The queue lends to and borrows from the other
queues in the `research` cohort, but never more than 8 extra cores.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: research-queues
  namespace: platform
spec:
  components:
    - name: research
      type: kueue/v1alpha1/queue
      properties:
        flavors:
          - name: on-demand
            nodeLabels:
              node.kubernetes.io/lifecycle: on-demand
          - name: spot
            nodeLabels:
              node.kubernetes.io/lifecycle: spot
            nodeTaints:
              - {key: spot, value: "true", effect: NoSchedule}
            tolerations:
              - {key: spot, operator: Equal, value: "true", effect: NoSchedule}
          - name: gpu
            nodeLabels:
              gpu: "on"
        resourceGroups:
          - flavors:
              - name: on-demand
                resources:
                  - {name: cpu, nominal: "32", borrowingLimit: "8"}
                  - {name: memory, nominal: 128Gi}
              - name: spot
                resources:
                  - {name: cpu, nominal: "64"}
                  - {name: memory, nominal: 256Gi}
          - flavors:
              - name: gpu
                resources:
                  - {name: nvidia.com/gpu, nominal: 4}
        cohort: research
        preemption:
          withinQueue: LowerPriority
          reclaimWithinCohort: Any
        localQueues:
          - namespace: vision
            name: research
          - namespace: nlp
            name: research
```

The spot flavour's taint and toleration go together. A flavour's `nodeTaints` admit only workloads that tolerate
them; with the matching toleration set on the flavour as well, Kueue no longer holds the taint against a workload, and
adds the toleration to the pods it admits on spot, so a team's components need no toleration of their own.
