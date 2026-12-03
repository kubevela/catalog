# keda

[KEDA](https://keda.sh) scales Kubernetes workloads on the events behind them: CPU and memory, a Prometheus query, a
queue or stream's backlog, a metrics API, Datadog, cron windows and 70 more scalers, down to zero where the triggers
allow. This addon installs it with its Helm chart and gives application teams these definitions:

| Definition | Type | What it does |
| --- | --- | --- |
| `keda/v1alpha1/autoscaler` | trait | A ScaledObject for the component's Deployment or StatefulSet: typed triggers, cron schedules, pause |
| `keda/v1alpha1/scaled-job` | component | Jobs started for each unit of work waiting, through a ScaledJob |
| `keda/v1alpha1/trigger-auth` | component | A TriggerAuthentication or ClusterTriggerAuthentication, from a `keda-credentials` Config and more |
| `keda/v1alpha1/pause-autoscaling` | workflow step | Pauses or resumes autoscaling for a stretch of a workflow |
| `keda/v1alpha1/http-autoscaler` | trait, with `httpAddon=true` | Scales on HTTP traffic through the KEDA HTTP add-on, down to zero and back |
| `keda-auto-scaler` | trait | The 2.x trait, as it was, hidden in VelaUX's picker |
| `keda-credentials` | config template | Scaler credentials as a Secret keyed by the names KEDA reads |

The crate's definitions are the `v1alpha1` API line of the `keda` crate, so an Application names them in full, as
`type: keda/v1alpha1/autoscaler`.

Needs KubeVela 1.12 or later. On 1.11, enable the previous version: `vela addon enable keda --version 2.8.3`.

## Enable

```shell
vela addon enable keda
```

This installs chart `2.21.1` from `https://kedacore.github.io/charts` into `keda`, on every cluster. KEDA 2.21 needs
Kubernetes 1.34 or later; on 1.33, pin KEDA 2.20 with `version=2.20.2`. Pass `clusters` to choose, and the addon's
parameters for the rest:

```shell
vela addon enable keda clusters='{local,edge-1}' replicas=2 highAvailability=true httpAddon=true
```

`installWith=flux` or `installWith=argo` hands the chart to Flux or Argo CD instead, with the fluxcd or argocd addon.

Upgrading from 2.x, which installed KEDA 2.8 into `kube-system` through the fluxcd addon, keeps it there:

```shell
vela addon upgrade keda namespace=kube-system migration.enabled=true
```

## Use it

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: ghcr.io/example/shop-web:1.8
        cpu: "0.5"
      traits:
        - type: keda/v1alpha1/autoscaler
          properties:
            minReplicas: 2
            maxReplicas: 20
            triggers:
              - name: cpu
                type: cpu
                value: 70
```

See the [addon's docs](https://kubevela.io/addons/catalog/keda/) for the triggers, credentials, schedules, the HTTP
add-on and the upgrade from 2.x.
