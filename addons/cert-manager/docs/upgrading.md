## Upgrading from 2.x

Version 2.x installed cert-manager `v1.9.1` through the fluxcd addon, as a Flux `HelmRelease` whose Helm release is
called `<namespace>-cert-manager`: `cert-manager-cert-manager`, unless you set its `namespace` parameter. 3.0.0 takes
that release over and upgrades it in place to `v1.21.3`, so the CRDs, and every Issuer, Certificate and Secret in them,
stay where they are throughout:

```shell
vela addon upgrade cert-manager migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Migrations** and choose **Upgrade**. Before the chart, on every cluster
2.x deployed to, `takeover-2x` suspends the 2.x `HelmRelease`, so Flux leaves the release alone when the upgrade removes
it, and records the release's name for the chart to upgrade. `vela addon upgrade` keeps the 2.x `namespace` and
`clusters` parameters, so it looks where 2.x installed. With `installWith=flux` or `argo`, which don't read the record,
name the release too: `releaseName=cert-manager-cert-manager`.

Without `migration.enabled=true`, or a `releaseName` of your own (below), the upgrade is refused before anything
changes, since the 2.x `HelmRelease` still manages the release and the chart would clash with it:

```
upgrading from cert-manager 2.x: its HelmRelease cert-manager/cert-manager still manages the release
cert-manager-cert-manager, and the chart would clash with it. Set migration.enabled=true for the addon to take it
over, or suspend the HelmRelease yourself and set releaseName=cert-manager-cert-manager
```

The `release-managed-by-2x` check runs as well, on each cluster, so an upgrade naming the release while its
`HelmRelease` still manages it waits at `migrate-pre` until you suspend it.

### Taking it over yourself

Suspend the `HelmRelease` on every cluster 2.x deployed to (run it with `--context` for each one), in the namespace 2.x
installed into, then upgrade naming the release:

```shell
NS=cert-manager   # the 2.x namespace parameter, if you set one
kubectl --context <context> -n $NS patch helmrelease cert-manager --type=merge -p '{"spec":{"suspend":true}}'
vela addon upgrade cert-manager releaseName=$NS-cert-manager
```

`vela addon upgrade` remembers `releaseName`, so you only pass it once.

:::warning
Do not skip the suspend. Without it, Flux uninstalls the release as soon as the upgrade removes its `HelmRelease`, and
cert-manager is down until KubeVela installs it again.
:::

### What changes

| 2.x | 3.0.0 |
| --- | --- |
| Needs the fluxcd addon | Needs nothing else. Disable fluxcd once nothing else uses it. |
| `dns01` made a `letsencrypt` ClusterIssuer, a Certificate and a token Secret | Those are left running, released from the addon: they are yours now. New issuers are the [`cert-manager/v1alpha1/issuer`](/addons/catalog/cert-manager/guide#issuer) component's, with credentials in a Secret you create. |
| `dns01.alidns` installed the alidns webhook | The webhook is left running, released from the addon. 3.0.0 does not install it. |
| `replicas` | Kept, and now sets the webhook and CA injector too. |
| `staging`, `installCRDs`, `upgradeCRD` | Accepted and ignored. CRDs are always installed and upgraded, and kept unless `keepCRDs=false`. |

The 2.x parameters stay in the addon's stored parameters, since `vela addon upgrade` cannot remove them. If you set `dns01`, its API token is among them, in the
`addon-secret-cert-manager` Secret in `vela-system`. 3.0.0 never reads it; remove it, keeping the other parameters, with
[jq](https://jqlang.org):

```shell
if params=$(kubectl -n vela-system get secret addon-secret-cert-manager -o json | jq -ce '.data // {} |
  if has("addonParameterDataKey") then .addonParameterDataKey | @base64d | fromjson else map_values(@base64d) end |
  del(.dns01)') && [ -n "$params" ]; then
  kubectl -n vela-system patch secret addon-secret-cert-manager --type=json \
    -p "[{\"op\":\"replace\",\"path\":\"/data\",\"value\":{\"addonParameterDataKey\":\"$(printf %s "$params" | base64 | tr -d '\n')\"}}]"
else
  echo "could not read the parameters in addon-secret-cert-manager: nothing changed" >&2
fi
```

It reads either form of the Secret: parameters as JSON under `addonParameterDataKey`, or one entry each, as an older
vela wrote them, and writes them back as the first. The patch runs only once they are read and rewritten, so a failed
read never empties them.
