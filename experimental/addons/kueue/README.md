# Kueue

Installs [Kueue](https://kueue.sigs.k8s.io), which queues workloads against a quota per team, so each starts when its
share of the cluster allows. The chart installs with the built-in `helmchart` component on every cluster, or the ones
`clusters` names, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kueue                     # Kueue 0.20.8
vela addon enable kueue hamiQuotas=true     # counting HAMi's GPU shares against quotas
```

| Definition | Type | What it is |
| --- | --- | --- |
| `kueue/v1alpha1/queue` | Component | A ClusterQueue, its LocalQueues and the ResourceFlavors it creates |
| `kueue/v1alpha1/queued` | Trait | Puts a component's workload in a LocalQueue |
| `kueue/v1alpha1/priority-class` | Component | A WorkloadPriorityClass |

The definitions are the `v1alpha1` API line of the `kueue` crate, so an Application names them in full, as
`type: kueue/v1alpha1/queue`; a bare `queue` is refused.

Needs KubeVela 1.12 or later and Kubernetes 1.34 or later. Kueue manages every namespace but `kube-system`, its own
and `vela-system`, and its webhooks refuse new pods there while it is down: see the
[addon docs](docs/index.md#which-namespaces-kueue-manages).

`version` is an exact chart version, at `0.20.0` or later. The chart is in an OCI registry, which the `vela` installer
pulls by exact version only; with `installWith=flux` or `argo` a range within one minor also works.

## Tests

```shell
vela def test experimental/addons/kueue/tests
```
