---
placement: after
---

## Two worker clusters, and a queue that sends work to them

The addon is enabled with `multiKueue.accessProviders` and a `managerImage` holding their plugins, and the cluster
inventory has written a ClusterProfile per worker into `kueue-system` (see
[Running workloads on other clusters with MultiKueue](/addons/catalog/kueue/guide#running-workloads-on-other-clusters-with-multikueue)).

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: multikueue
  namespace: vela-system
spec:
  components:
    - name: workers
      type: kueue/v1alpha1/multikueue
      properties:
        clusters:
          - name: worker-1
          - name: worker-2
            clusterProfile: gpu-east
    - name: ml-team
      type: kueue/v1alpha1/queue
      dependsOn: [workers]
      properties:
        flavors:
          - name: default-flavor
        resourceGroups:
          - flavors:
              - name: default-flavor
                resources:
                  - {name: cpu, nominal: "16"}
                  - {name: memory, nominal: 64Gi}
        localQueues:
          - namespace: ml
            name: training
        admissionChecks: [workers]
```

Each worker runs Kueue too, with a ClusterQueue `ml-team` and a LocalQueue `training` in `ml`, without the check. A
workload queued on this cluster waits here, and runs on whichever worker admits it first.

The component is healthy once the AdmissionCheck is active and every worker connected, as
`Active, 2 worker clusters connected`. A worker that isn't connected is named with Kueue's reason, such as
`worker worker-2: <reason>: <message>`.

The definition reaches workers through ClusterProfiles only: it has no kubeconfig field, and refuses one, since a
kubeconfig keeps a long-lived worker credential on this cluster.
