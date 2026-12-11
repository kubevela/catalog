## Upgrading Dapr

Set `version` one minor on, such as from `1.18.4` to `1.19.3`, or to a newer patch:

```shell
vela addon enable dapr version=1.19.3
```

The CRDs Job applies the new release's CRDs first, then the chart upgrades the control plane. Dapr supports one minor
at a time, so skipping a minor, a downgrade, and a new major are refused before anything changes. Apps' sidecars move
to the new version as their pods restart, so restart them once the control plane is healthy:

```shell
kubectl rollout restart deployment -n <namespace> <deployment>
```

A newer addon release brings a newer Dapr minor and the schema of its components; the addon refuses a Dapr newer than
the CRDs it knows.

## Upgrading from 1.0.0

The experimental dapr 1.0.0 installed Dapr 1.6 through the fluxcd addon: a Flux HelmRelease, `vela-system/dapr`, ran
the chart into `vela-system`. 2.0.0 installs Dapr 1.19 into `dapr-system`, and Dapr supports upgrades only one minor
at a time, so twelve minors on there's no upgrade in place. The way over is a reinstall, and the upgrade is refused
until it's done, while 1.0.0's HelmRelease is still there:

```
the dapr 1.0.0 addon's HelmRelease vela-system/dapr still runs Dapr 1.6, which holds the cluster-wide objects this
version's chart installs, and Dapr upgrades only one minor at a time. Reinstall instead: disable the addon (vela addon
disable dapr), which uninstalls Dapr 1.6 and keeps its CRDs and your Components, then enable this version. Apps get
the new sidecar as their pods restart
```

The refusal comes from a check that runs as a Job in `vela-system` ahead of the chart, reading that one HelmRelease
and changing nothing. `vela status addon-dapr -n vela-system` shows its step, `migrate-pre`, as failed; the message
above is in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-dapr,batch.kubernetes.io/job-name --tail=3 --prefix
```

With `chartInstall=false` the upgrade is refused outright, as replacing 1.0.0 would delete its HelmRelease, and Flux
would uninstall Dapr with it.

To reinstall:

1. Disable 1.0.0. Flux uninstalls Dapr 1.6, and the CRDs, which Helm never deletes, stay, with every Component and
   Subscription in them. If Applications use 1.0.0's traits, `vela addon disable` refuses, naming them; `--force` goes
   ahead, and the traits come back under the same names with 2.0.0.

   ```shell
   vela addon disable dapr --force
   ```

2. Enable 2.0.0. The CRDs Job upgrades the CRDs in place, and the chart installs Dapr 1.19.3 into `dapr-system`.

   ```shell
   vela addon enable dapr
   ```

3. Restart the apps' pods, so the injector gives them a 1.19 sidecar. Until they restart, their 1.6 sidecars have no
   control plane, so plan the move for a quiet window.

The fluxcd addon stays enabled: 2.0.0 needs it only with `installWith=flux`.
