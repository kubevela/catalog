# Kueue

Installs [Kueue](https://kueue.sigs.k8s.io), which queues workloads against a quota per team, so each starts when its
share of the cluster allows. The chart installs with the built-in `helmchart` component on every cluster, or the ones
`clusters` names, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kueue                     # Kueue 0.21.2
vela addon enable kueue hamiQuotas=true     # counting HAMi's GPU shares against quotas
```

| Definition | Type | What it is |
| --- | --- | --- |
| `kueue/v1alpha1/queue` | Component | A ClusterQueue, its LocalQueues and the ResourceFlavors it creates |
| `kueue/v1alpha1/local-queue` | Component | A LocalQueue in a team's own namespace, on a ClusterQueue the platform made |
| `kueue/v1alpha1/queued` | Trait | Puts a component's workload in a LocalQueue |
| `kueue/v1alpha1/priority-class` | Component | A WorkloadPriorityClass, optionally kept to some namespaces |
| `kueue/v1alpha1/multikueue` | Component | MultiKueue's AdmissionCheck, sending a queue's workloads to worker clusters through ClusterProfiles |
| `kueue/v1alpha1/queue-status` | Source | What a LocalQueue is doing: active, waiting, running, usage |

The definitions are the `v1alpha1` API line of the `kueue` crate, so an Application names them in full, as
`type: kueue/v1alpha1/queue`; a bare `queue` is refused.

Needs KubeVela 1.12 or later and Kubernetes 1.34 or later; Kueue 0.21 needs 1.35, so on 1.34 set `version=0.20.11`. Kueue manages every namespace but `kube-system`, its own
and `vela-system`, and its webhooks refuse new pods there while it is down: see the
[addon docs](docs/index.md#which-namespaces-kueue-manages).

`version` is an exact chart version, from `0.20.0` up to the 0.21 line, and can't go back from 0.21 to 0.20. The chart is in an OCI registry, which the `vela` installer
pulls by exact version only; with `installWith=flux` or `argo` a range within one minor also works.

## Tests

```shell
vela def test experimental/addons/kueue/tests
```
