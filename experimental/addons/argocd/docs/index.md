---
title: Argo CD
---

The argocd addon installs [Argo CD](https://argo-cd.readthedocs.io), which syncs what is in Git repositories, Helm
chart repositories and OCI registries into the cluster and keeps it there. Application teams use it to deliver a chart
or a directory of manifests as one component; platform teams use it as the installer for other addons, which take
`installWith=argo` to install their chart through an Argo CD Application rather than KubeVela's own `helmchart`.

The addon's definition is the `v1alpha1` API line of the `argocd` crate, so an Application names it in full, as
`argocd/v1alpha1/application`; the installed definition is `argocd-v1alpha1-application`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. It has
its own reference page, linked from the [addon's overview](/addons/catalog/argocd/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable argocd
```

This installs Argo CD `3.6.3`, from the `argo-cd` chart `10.20.2` in `https://argoproj.github.io/argo-helm`, into the
`argocd` namespace, on every cluster, or the ones `clusters` names. The namespace is fixed: other addons'
`installWith=argo` write their Applications there. Check it is running:

```shell
vela status addon-argocd -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.34 or later, the oldest Argo CD 3.6 is tested on. Argo CD
installs with KubeVela's own `helmchart` component only: `installWith=argo` would have Argo CD install itself, so it is
refused, and so is `flux`.

### What runs

The application controller, the API server and UI, the repo server, the ApplicationSet controller and Redis. Dex
(`dex=true`) and the notifications controller (`notifications=true`) are off unless asked for. `replicas` scales the API
server, the repo server and the ApplicationSet controller; the application controller runs one. `highAvailability`
adds a PodDisruptionBudget to each part, and needs `replicas` of 2 or more. Redis stays a single pod: for Redis HA, set
the chart's `redis-ha` values through `values`.

To reach the UI, port-forward the server, and read the first admin password from its Secret:

```shell
kubectl -n argocd port-forward svc/argocd-server 8080:443
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
```

Behind an ingress or gateway that terminates TLS, set `insecure=true` so the server speaks plain HTTP to it.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/argocd/parameters) page. A parameter
left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no parameter, the
hidden `values` parameter passes the
[chart values](https://github.com/argoproj/argo-helm/blob/argo-cd-10.20.2/charts/argo-cd/values.yaml) as they are, and
overrides what the parameters set. Nothing checks them, so use it at your own risk.

### Chart version

`version` takes an exact chart version, `10.20.2` by default, at `8.0.0` (Argo CD 3.0) or later. A range within one
major, such as `^10.20.0`, works too, and takes the newest chart in it each time the addon's Application reconciles, so
Argo CD upgrades in place without an addon upgrade. That is why the default is an exact version. An addon upgrade
refuses a `version` older than the one installed.

### What disabling leaves

The chart ships Argo CD's CRDs in `templates/`. With `keepCRDs` on, the default, the chart marks them
`helm.sh/resource-policy: keep` and KubeVela's clean-up leaves them, so disabling the addon removes Argo CD and leaves
every Argo CD Application and AppProject object in place, with what they deployed. With `keepCRDs=false` disabling
deletes the CRDs, and every Argo CD Application with them; an Application still carrying Argo CD's deletion finalizer
then waits for a controller that is gone, so delete the Applications first.

## Upgrading from 0.1.0

The experimental argocd 0.1.0 applied Argo CD `2.3.3`'s manifests itself, with no chart. 1.0.0 takes that install over
and upgrades it in place to Argo CD `3.6.3`, so the CRDs, every Argo CD Application and AppProject, and what they
deployed stay where they are throughout:

```shell
vela addon enable argocd migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. Before the chart, on every cluster 0.1.0
deployed to:

1. `installed-by-0x` checks the install is as 0.1.0 made it, and refuses otherwise (below).
2. `takeover-0x` marks what 0.1.0 applied and the chart renders under the same names (the CRDs, the ConfigMaps and
   `argocd-secret`, Redis, and the application controller's RBAC) as the `argocd` Helm release's, so the chart adopts
   them rather than refusing them.
3. `recreate-0x` deletes the application controller StatefulSet and the repo server Deployment, whose selectors the
   chart changes and Kubernetes can't, so the chart creates them again.

After the chart, `clean-up-0x` deletes what 0.1.0 applied that 1.0.0 has no use for and that holds no state: its
NetworkPolicies, the `argocd-metrics` Service, and Redis's ServiceAccount and RoleBinding. The `argocd` namespace and
the `default` AppProject are left in place, released from the addon.

It also deletes 0.1.0's definitions. 1.0.0 replaces them like this:

| 0.1.0 definition | In 1.0.0 |
| --- | --- |
| `argo-app` | `argocd/v1alpha1/application` |
| `helm` | `argocd/v1alpha1/application`, with `chart` and `repoURL`. 0.1.0's `helm` also clashed with the fluxcd addon's definition of the same name. |
| `argocd-cluster-credential` | None. Write the cluster Secret Argo CD reads yourself. |
| `argocd-repository-credential` | None. Write the repository Secret Argo CD reads yourself. |
| `argocd-project` | None. It never applied on KubeVela 1.12; write the AppProject yourself. |

A 0.1.0 definition an Application still uses is kept until the Application moves off it, so the upgrade breaks
nothing. It still belongs to the addon, so disabling argocd deletes it.

Argo CD stops syncing between the recreate and the chart's new controller starting, usually under a minute. What it
deployed keeps running: nothing is deleted, only not reconciled until the new controller catches up.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy.

### When the upgrade is refused

Without `migration.enabled=true` the upgrade is refused before anything changes:

```
upgrading from argocd 0.1.0, which applied Argo CD's manifests itself: the chart can't install over them. Set
migration.enabled=true for the addon to take them over in place, recreating the application controller and repo
server, or disable 0.1.0 first and enable this version fresh
```

When the install doesn't look as 0.1.0 made it, `installed-by-0x` stops the upgrade at `migrate-pre`, changing
nothing, and names what it found. `vela status addon-argocd -n vela-system` shows the step as not healthy; the reason is
in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-argocd,batch.kubernetes.io/job-name --tail=3 --prefix
```

```
installed-by-0x refused: argocd 0.1.0's install in argocd isn't as the addon made it, so the chart can't take it over
safely: ConfigMap argocd-gpg-keys-cm is missing. Re-enable 0.1.0 to put them back and upgrade again, or disable 0.1.0
and enable this version fresh
```

### If it fails part-way

A failure after the takeover started (the chart failing to install, say) leaves the CRDs, the Argo CD Applications and
what they deployed in place. Fix the cause and run the upgrade again: the takeover picks up where it stopped. Don't go
back: once the chart has started, re-enabling 0.1.0 leaves its application controller crash-looping, as Argo CD 2.3.3
refuses the settings the chart wrote into `argocd-cm`.

## Delivering with Argo CD

`argocd/v1alpha1/application` writes an Argo CD Application into `argocd` and reports its sync and health:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: guestbook
  namespace: apps
spec:
  components:
    - name: guestbook
      type: argocd/v1alpha1/application
      properties:
        repoURL: https://github.com/argoproj/argocd-example-apps
        path: guestbook
```

A chart takes `chart` in place of `path`, from a Helm repository (`https://`) or an OCI registry (`oci://`, the path
above the chart), with its version in `targetRevision` and its values under `helm.values`. What Argo CD applies goes
into the component's namespace unless `destination.namespace` names another, and by default Argo CD syncs on every
change, prunes what leaves the source, and undoes changes made in the cluster. The component is healthy once Argo CD
reports it `Synced` and `Healthy`; otherwise its status carries Argo CD's error, or the failed sync's message.

Removing the component deletes the Argo CD Application, and Argo CD deletes what it applied. Set `cascade=false` to
leave that running.
