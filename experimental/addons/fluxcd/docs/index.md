---
title: Flux
---

The fluxcd addon installs [Flux](https://fluxcd.io), which keeps a cluster in step with what is in Git repositories,
OCI artifacts and Helm chart repositories. Application teams use it to deliver a Helm chart or a directory of manifests
as one component that Flux keeps up to date; platform teams use it as the installer for other addons, which take
`installWith=flux` to install their chart through a Flux `HelmRelease` rather than KubeVela's own `helmchart`.

The addon's own definitions are the `v1alpha1` API line of the `fluxcd` crate, so an Application names each one in
full, as `fluxcd/v1alpha1/helm-release`; the installed definition is `fluxcd-v1alpha1-helm-release`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/fluxcd/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable fluxcd
```

This installs Flux `2.10.0`, from the `flux2` chart `2.20.0` in `https://fluxcd-community.github.io/helm-charts`, into
`flux-system`, on every cluster, or the ones `clusters` names. The chart is the Flux community's; the Flux project itself
publishes manifests and the Flux Operator. Check it is running:

```shell
vela status addon-fluxcd -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.35.2 or later, the oldest Flux 2.10 supports. Flux installs
with KubeVela's own `helmchart` component only: `installWith=flux` would have Flux install itself, so it is refused, and
so is `argo`.

### What runs

By default every controller of a standard Flux install runs: source, helm, kustomize, notification, and the two image
automation controllers. `onlyHelmComponents=true` runs the source and helm controllers alone, which is all another
addon's `installWith=flux` needs; the `kustomize` definitions, and `fluxcd/v1alpha1/kustomization`, are then left out.
`notifications=false` leaves out the notification controller alone.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/fluxcd/parameters) page. A parameter
left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no parameter, the
hidden `values` parameter passes the
[chart values](https://github.com/fluxcd-community/helm-charts/blob/flux2-2.20.0/charts/flux2/values.yaml) as they are,
and overrides what the parameters set. Nothing checks them, so use it at your own risk.

### Chart version

`version` takes an exact chart version, `2.20.0` by default, at `2.17.0` (Flux 2.7) or later: the definitions write
the APIs Flux has served since then, `source.toolkit.fluxcd.io/v1`, `helm.toolkit.fluxcd.io/v2` and
`image.toolkit.fluxcd.io/v1`. A range within one major, such as `^2.20.0`, works too:

```shell
vela addon enable fluxcd 'version=^2.20.0'
```

A range takes the newest chart in it each time the addon's Application reconciles, so Flux upgrades in place when a new
chart is published, without an addon upgrade. That is why the default is an exact version. An addon upgrade refuses a
`version` older than the one installed.

### What disabling leaves

The chart ships Flux's CRDs in `templates/`. With `keepCRDs` on, the default, the addon marks them
`helm.sh/resource-policy: keep` and KubeVela's clean-up leaves them, so disabling the addon removes the controllers and
leaves every HelmRelease, Kustomization and source in place, unreconciled until Flux runs again. With `keepCRDs=false`
disabling deletes the CRDs, and every Flux object with them.

## Delivering a Helm chart

`fluxcd/v1alpha1/helm-release` installs a chart from a Helm repository (`https://`) or an OCI registry (`oci://`), and
adds the Flux source for it, named after the component:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: podinfo
  namespace: apps
spec:
  components:
    - name: podinfo
      type: fluxcd/v1alpha1/helm-release
      properties:
        chart: podinfo
        version: "6.9.2"
        repoURL: https://stefanprodan.github.io/podinfo
        values:
          replicaCount: 2
```

From an OCI registry, `repoURL` is the registry path above the chart, and `version` may be a range such as `^6`, which
Flux follows as new charts are pushed. A chart in a Git repository, or a source shared by several releases, is named by
`sourceRef` instead of `repoURL`. The component is healthy once the HelmRelease is `Ready`; its status names the chart
and version Helm installed, or the source's error when the chart can't be fetched.

## Delivering manifests

`fluxcd/v1alpha1/kustomization` applies a directory from a Git repository or an OCI artifact, and prunes what leaves it:

```yaml
    - name: podinfo
      type: fluxcd/v1alpha1/kustomization
      properties:
        git:
          url: https://github.com/stefanprodan/podinfo
          tag: "6.9.2"
        path: ./kustomize
        targetNamespace: podinfo
        wait: true
```

To share one repository between several Kustomizations or HelmReleases, add it once as a
`fluxcd/v1alpha1/git-repository` (or `oci-repository`) component and name it in each one's `sourceRef`.

## The verified addon's definitions

The addon also ships the definitions of the verified fluxcd addon, with their parameters unchanged: the `helm` and
`kustomize` components, and the `helm-labels`, `kustomize-patch`, `kustomize-json-patch` and `kustomize-strategy-merge`
traits, along with the `helm-repository` config template. They write the APIs Flux 2.10 serves, so Applications using
them, and the addons that install through `type: helm`, carry on unchanged. New Applications are better served by the
`fluxcd/v1alpha1` definitions, which name their parameters more plainly and report Flux's own status.

## Upgrading from 3.x

This addon has the same name as the verified fluxcd addon, 3.x, and a higher version, 4.0.0. With the experimental
registry added, `vela addon upgrade fluxcd`, and any addon that depends on fluxcd, take 4.0.0.

3.x applied Flux 2.1's CRDs and controllers itself, with no chart, and stored most of Flux's objects at beta API
versions Flux 2.10 no longer serves. 4.0.0 takes that install over and upgrades it in place, so the CRDs, every
HelmRelease, Kustomization, source and image object, and what they deployed stay where they are throughout:

```shell
vela addon upgrade fluxcd migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. Before the chart, on every cluster 3.x
deployed to:

1. `installed-by-3x` checks the install is as 3.x made it, and refuses otherwise (below).
2. `stop-3x` deletes 3.x's controllers. They run without leader election under other names than the chart's, so they
   would reconcile beside the new ones, and they stop working once the CRDs no longer serve their APIs.
3. `takeover-3x` marks 3.x's CRDs and its `cluster-reconciler` binding as the `fluxcd` Helm release's, so the chart
   adopts them rather than refusing them.

Then a Job, `fluxcd-crd-hops-<hash>` in `vela-system`, moves the objects to the versions today's CRDs store. No one Flux
release serves both 3.x's versions and today's, so it goes in two hops: it applies Flux 2.6's CRDs and runs
`flux migrate`, which stores every object again at the CRD's storage version, then does the same with Flux 2.7's. Only
then does the chart install, with Flux 2.10's CRDs and controllers. Each hop applies a CRD only where the cluster has
it, so an install with `onlyHelmComponents` gets no image CRDs.

The Job downloads each controller's CRDs from its GitHub release, pinned to the versions in the flux2 charts 2.16.4
and 2.17.2. Where clusters can't reach GitHub, put a mirror behind `fluxReleasesURL`, laid out as
`<fluxReleasesURL>/<controller>/releases/download/<version>/<controller>.crds.yaml`. It takes `flux` from the
`ghcr.io/fluxcd/flux-cli` image, pinned by digest, which `imageRegistry` moves with Flux's other images. It may only
read CRDs, patch Flux's own, and read and rewrite Flux's objects.

After the chart, `clean-up-3x` deletes what 3.x applied that 4.0.0 has no use for and that holds no state: its
controllers' ServiceAccounts, ClusterRoles and bindings, and the `fluxcd-source-controller` Service. The namespace and
the CRDs are left in place. The new helm controller picks up each HelmRelease from its Helm release history, and the
new source controller serves each source's artifact again once it has reconciled it.

Nothing reconciles Flux's objects from `stop-3x` until the chart's controllers start, usually a few minutes. What Flux
deployed keeps running: nothing is deleted, only not reconciled until the new controllers catch up.

4.0.0's `helm`, `kustomize` and the other verified definitions write Flux 2.10's APIs. They are applied when the
upgrade starts, so an Application using them that reconciles before the first hop is done fails to apply and retries.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy.

### When the upgrade is refused

Without `migration.enabled=true` the upgrade is refused before anything changes:

```
upgrading from fluxcd 3.x, which applied Flux's manifests itself: the chart can't install over them. Set
migration.enabled=true for the addon to take them over in place, moving Flux's objects to the API versions it serves
today, or disable 3.x first and enable this version fresh
```

When the install doesn't look as 3.x made it, `installed-by-3x` stops the upgrade at `migrate-pre`, changing nothing,
and names what it found. `vela status addon-fluxcd -n vela-system` shows the step as not healthy; the reason is in the
Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-fluxcd,batch.kubernetes.io/job-name --tail=3 --prefix
```

```
installed-by-3x refused: fluxcd 3.x's install in flux-system isn't as the addon made it, so the chart can't take it
over safely: CustomResourceDefinition helmreleases.helm.toolkit.fluxcd.io is not the 3.x addon's. Re-enable 3.x to put
them back and upgrade again, or disable 3.x and enable this version fresh
```

### If it fails part-way

A failure after the takeover started (the chart failing to install, say) leaves the CRDs, every Flux object and what
they deployed in place, with no Flux controller running. Fix the cause and run the upgrade again: the takeover picks up
where it stopped, and the CRD hops, once done, aren't repeated. Don't go back: once the CRD hops have run,
re-enabling 3.x brings back controllers that crash-loop, since the CRDs no longer serve their APIs.

