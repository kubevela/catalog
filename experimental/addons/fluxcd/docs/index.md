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

## Coming from the verified fluxcd addon

This addon has the same name as the verified fluxcd addon, 3.x, and a higher version, 4.0.0. With the experimental
registry added, `vela addon upgrade fluxcd`, and any addon that depends on fluxcd, take 4.0.0.

Moving a running 3.x install onto it in place is not supported. 3.x applied Flux 2.1's CRDs and controllers itself,
storing objects at API versions Flux 2.10 no longer serves, and the chart can't take those CRDs over. Disable 3.x, which
leaves the CRDs and every Flux object, then follow [Flux's upgrade guide](https://fluxcd.io/flux/installation/upgrade/)
for the stored versions before enabling this addon.
