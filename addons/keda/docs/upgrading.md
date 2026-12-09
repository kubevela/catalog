## Upgrading from 2.x

Version 2.x installed KEDA `2.8.2` through the fluxcd addon, as a Flux `HelmRelease` called `kedacore` in
`kube-system` on every cluster, whose Helm release is `kedacore` in `kube-system` too. 3.0.0 takes that release over
and upgrades it in place to KEDA `2.21.1`, so the CRDs, and every ScaledObject and TriggerAuthentication in them, stay
where they are throughout.

KEDA 2.8 makes its HPAs as `autoscaling/v2beta2`, which Kubernetes 1.26 removed. So on Kubernetes 1.26 or later, 2.x
scaled nothing: each ScaledObject was accepted, and no HPA ever came of it. After the upgrade, KEDA makes the HPAs, and
every ScaledObject starts scaling its workload for the first time, at whatever its triggers say. Read through them
before you upgrade, `minReplicas` and `maxReplicas` above all, since the replica counts running now are the ones set by
hand or by the Deployment.

Helm can't move a release to another namespace, so the upgrade keeps KEDA in `kube-system`:

```shell
vela addon upgrade keda namespace=kube-system migration.enabled=true
```

In VelaUX, set **Namespace** to `kube-system`, switch on **Run Migrations** under **Migrations**, and choose
**Upgrade**. Before the chart, on every cluster 2.x deployed to:

1. `removed-settings-2x` lists every ScaledObject, ScaledJob, TriggerAuthentication and ClusterTriggerAuthentication,
   and stops the upgrade if one carries a setting KEDA has removed since 2.8 (below), naming each;
2. `takeover-2x` suspends the 2.x `HelmRelease`, so Flux leaves the release alone when the upgrade removes it, and
   records the release's name for the chart to upgrade.

`vela addon upgrade` keeps the 2.x `clusters` parameter, so it looks where 2.x installed. With `installWith=flux` or
`argo`, which don't read the record, name the release too: `releaseName=kedacore`.

Without `namespace=kube-system`, the upgrade is refused before anything changes:

```
upgrading from keda 2.x: its release kedacore lives in kube-system, and Helm can't move a release to another
namespace. Set namespace=kube-system and migration.enabled=true for the addon to take it over
```

### Settings KEDA no longer reads

KEDA has dropped settings since 2.8, and a ScaledObject still carrying one fails after the upgrade, where it would
have been accepted before. `removed-settings-2x` refuses the upgrade while any object has one:

| Setting | Removed in |
| --- | --- |
| `metricName` in any trigger's metadata | 2.12 |
| `type` in a cpu or memory trigger's metadata (use the trigger's `metricType`) | 2.18 |
| prometheus `cortexOrgID` (use `customHeaders`) | 2.15 |
| `pulsar` `msgBacklog` (use `msgBacklogThreshold`) | 2.16 |
| external `tlsCertFile` | 2.17 |
| ibmmq `tls`, gcp-pubsub `subscriptionSize`, huawei-cloudeye `minMetricValue`, influxdb `authToken`, azure-data-explorer `clientSecretFromEnv` | 2.20 |
| temporal `buildId`, `selectAllActive`, `selectUnversioned` | 2.21 |
| the `stan` scaler | 2.17 |
| pod identity `azure` and `aws-kiam` (use `azure-workload` and `aws`) | 2.15 and 2.16 |

Change each object where it is written (for a `keda-auto-scaler` trait, in the Application) and upgrade again.

KEDA 2.21 also mints service account tokens only for allowed audiences. A TriggerAuthentication using HashiCorp
Vault's Kubernetes auth or `boundServiceAccountToken` needs the steps in [Service account tokens, from KEDA
2.21](/addons/catalog/keda/#service-account-tokens-from-keda-221) before it works again. No check catches these, so
search for them first:

```shell
kubectl get triggerauthentications,clustertriggerauthentications -A -o json |
  jq -r '.items[] | select(.spec.hashiCorpVault.authentication == "kubernetes" or .spec.boundServiceAccountToken != null) |
    "\(.kind) \(.metadata.namespace // "")/\(.metadata.name)"'
```

### Taking it over yourself

Suspend the `HelmRelease` on every cluster 2.x deployed to (run it with `--context` for each one), then upgrade naming
the release:

```shell
kubectl --context <context> -n kube-system patch helmrelease kedacore --type=merge -p '{"spec":{"suspend":true}}'
vela addon upgrade keda namespace=kube-system releaseName=kedacore
```

`vela addon upgrade` remembers both, so you only pass them once. `removed-settings-2x` runs here too.

:::warning
Do not skip the suspend. Without it, Flux uninstalls the release as soon as the upgrade removes its `HelmRelease`, and
with it the CRDs Flux installed, taking every ScaledObject with them.
:::

### What changes

| 2.x | 3.0.0 |
| --- | --- |
| Needs the fluxcd addon | Needs nothing else. Disable fluxcd once nothing else uses it. |
| KEDA in `kube-system` | Stays in `kube-system` after an upgrade. A fresh install goes to `keda`. |
| `upgradeCRD` | Accepted and ignored. CRDs are always installed and upgraded, and kept unless `keepCRDs=false`. |
| `clusters` | Kept, with the same meaning: every cluster unless named. |
| The `keda-auto-scaler` trait | Unchanged, plus a status message, and refused beside another autoscaler on the same workload. |
| `http-autoscaler` and the trait in `keda/v1alpha1/autoscaler` | New: see [Scaling a workload](/addons/catalog/keda/#scaling-a-workload) |

## Upgrading within 3.x

A move from KEDA 2.20 to 2.21 within 3.x asks you to acknowledge the [token audience
change](https://keda.sh/docs/2.21/migration/#service-account-token-audiences) first, as `vela addon upgrade` says. A
major version of KEDA, a downgrade, and a patch downgrade are refused.
