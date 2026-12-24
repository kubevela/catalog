# Volcano (experimental)

Installs [Volcano](https://volcano.sh), a batch scheduler that starts a job's pods as a gang, all or none, in queues
that share the cluster between teams, from its chart into `volcano-system`, on every cluster, or the ones `clusters`
names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable volcano                    # Volcano 1.16.1
vela addon enable volcano installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `volcano/v1alpha1/job` | Component | A Volcano Job: tasks of pods started together or not at all, in a queue, with the MPI, PyTorch and TensorFlow plugins |
| `volcano/v1alpha1/cron-job` | Component | A Volcano Job on a schedule |
| `volcano/v1alpha1/queue` | Component | A queue: a team's share of the cluster, by weight, with a cap and a guarantee |
| `volcano/v1alpha1/scheduling` | Trait | Hands a Deployment's, StatefulSet's or Job's pods to Volcano, in a queue, as a gang |
| `volcano-job`, `volcano-queue`, `volcano-pod-group` | Component | 1.0.0's, as released: Volcano's own fields, unchecked |

The crate's definitions are the `v1alpha1` API line of the `volcano` crate, so an Application names each in full, as
`type: volcano/v1alpha1/job`.

This replaces the experimental volcano 1.0.0, which applied Volcano's manifests as raw resources, its images at
`:latest`. An upgrade from 1.0.0 takes its install over in place with `migration.enabled=true`, keeping the CRDs and
every Volcano Job and Queue: see Upgrading from 1.0.0 in `docs/upgrading.md`.

Needs KubeVela 1.12 or later and Kubernetes 1.24 or later. `version` is a Volcano version at `1.14.0` or later, or a
range within 1. The chart's CRDs upgrade with it; disabling the addon leaves them, with every Volcano Job and Queue.

## Tests

```shell
vela def test experimental/addons/volcano/tests
```
