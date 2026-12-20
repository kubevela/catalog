Kueue moves one minor at a time, and the addon carries two: 0.20 and 0.21, each with its chart's default manager
configuration. `version` picks the chart; the addon writes the configuration for that minor.

| From | To | What happens |
| --- | --- | --- |
| a 0.21 patch | a later 0.21 patch | Upgrades in place |
| 0.20 | 0.21 | Upgrades in place, once the CRDs store `v1beta2` only and no removed gate is set (below) |
| 0.21 | 0.20 | Refused: 0.21's visibility APIService sets a `caBundle` that 0.20's can't take, so the API server refuses both. Stay on 0.21 |
| 0.20 or 0.21 | a later minor | Refused: it comes with a later addon |
| a patch | an earlier patch | Refused by the addon's upgrade rules |

## From 0.20 to 0.21

Kueue 0.21 serves its APIs as `v1beta2` only. Before 0.21 installs, the addon reads each of Kueue's CRDs, and refuses
while any still lists `v1beta1` in `status.storedVersions`, naming them:

```
Kueue's CRDs on this cluster still list v1beta1 as stored (workloads.kueue.x-k8s.io), which Kueue 0.21 refuses. Nothing was changed. Run Kueue's hack/migrate-to-v1beta2.sh and drop v1beta1 from each CRD's status.storedVersions, or enable with version=0.20.11 first
```

So upgrade in three steps:

1. Enable `version=0.20.11`, the newest 0.20, which stores `v1beta2`.
2. Run Kueue's [`hack/migrate-to-v1beta2.sh`](https://github.com/kubernetes-sigs/kueue/blob/v0.21.2/hack/migrate-to-v1beta2.sh)
   (`--help` lists its options), which rewrites every stored object as `v1beta2`. It needs bash 4 or later (macOS ships
   3.2), and on 0.20, which no longer serves `v1beta1`, it reads through `v1beta2`:

   ```shell
   bash migrate-to-v1beta2.sh --kubectl-get-api-version=v1beta2
   ```

   Then drop `v1beta1` from each CRD's `status.storedVersions`, as the script's help says:

   ```shell
   for c in $(kubectl get crd -o name | grep kueue.x-k8s.io); do
     kubectl patch "$c" --subresource=status --type=merge -p '{"status":{"storedVersions":["v1beta2"]}}'
   done
   ```

3. Enable `version=0.21.2`.

Kueue 0.21 also removed three feature gates, and won't start with one listed. The addon refuses
`ManagedJobsNamespaceSelectorAlwaysRespected`, `MultiKueueManagerQuotaAutomation` and
`TASReplaceNodeDueToNotReadyOverFixedTime` in `featureGates` on 0.21: drop them before the upgrade.

`networkPolicy`, `multiKueue` and the `disaggregatedset.x-k8s.io/disaggregatedset` integration are 0.21's; the addon
refuses them on 0.20.

## Kubernetes 1.34

Kueue 0.21 needs Kubernetes 1.35. On 1.34 the addon refuses it, and names the version to use:

```
Kueue 0.21 needs Kubernetes 1.35 or later, and this cluster runs 1.34: set version=0.20.11, the newest 0.20
```

Upgrade the cluster first, then Kueue.
