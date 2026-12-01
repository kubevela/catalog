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
