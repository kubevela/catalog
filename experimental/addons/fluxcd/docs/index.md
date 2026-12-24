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
publishes manifests and the Flux Operator, which the addon installs instead with `operator=true` (see
[Installing with the Flux Operator](#installing-with-the-flux-operator)). Check it is running:

```shell
vela status addon-fluxcd -n vela-system
```

The addon needs KubeVela 1.12 or later. Installing Flux needs Kubernetes 1.35.2 or later, the oldest Flux 2.10 supports
(see its [release notes](https://github.com/fluxcd/flux2/releases/tag/v2.10.0)); with `chartInstall=false` the addon
installs the definitions alone, on an older cluster too. KubeVela's own `helmchart` component installs Flux unless you
have Argo CD do it (see [Installing Flux with Argo CD](#installing-flux-with-argo-cd)).

### What runs

By default every controller of a standard Flux install runs: source, helm, kustomize, notification, and the two image
automation controllers. `onlyHelmComponents=true` runs the source and helm controllers alone, which is all another
addon's `installWith=flux` needs; the definitions for the controllers it leaves out (the `kustomize` ones,
`fluxcd/v1alpha1/kustomization`, image automation and notifications) are left out with them. `notifications=false`
leaves out the notification controller and its definitions alone. `sourceWatcher=true` adds the source watcher, which
is off by default, as it is in the chart.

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

Disabling leaves the `flux-system` namespace either way. After a time on the Flux Operator route it also holds the
operator's ResourceQuota `critical-pods-flux-system` and Secret `flux-operator-entitlement`.

### Installing Flux with Argo CD

`installWith=argo` has Argo CD install the `flux2` chart (or, with `operator=true`, the Flux Operator's) through an
Argo CD Application in the `argocd` namespace, in place of the `helmchart` component. It needs the argocd addon 1.0.0 or
later, which comes in as a dependency if it isn't enabled already.

```shell
vela addon enable fluxcd installWith=argo
```

`installWith` takes `vela` or `argo`, never `flux`: Flux can't install itself. A few things work differently on Argo CD:

- The upgrade from 3.x and a switch between the chart and the Flux Operator hand Flux's objects over through the Helm
  release the `vela` installer keeps, so both are refused on `argo`. Run them with `installWith=vela`, then move to
  `argo`.
- Moving a running Flux from `vela` to `argo` reinstalls it: the `helmchart` release is uninstalled and Argo CD installs
  Flux again, so its controllers are down for a short while. The CRDs, and every Flux object, stay.
- Moving back from `argo` to `vela` is refused: Argo CD applies the chart's objects without Helm's ownership marks, so
  Helm won't take them over. Either disable the addon and enable it again with `installWith=vela`, which reinstalls
  Flux and keeps its CRDs and every Flux object, or move it in place by hand, with no reinstall:

  1. Remove the finalizer from the Argo CD Application, so deleting it leaves Flux running:
     `kubectl -n argocd patch applications.argoproj.io fluxcd --type=json -p '[{"op":"remove","path":"/metadata/finalizers"}]'`
  2. Label every object the Application lists in its `status.resources` `app.kubernetes.io/managed-by=Helm`, and
     annotate it `meta.helm.sh/release-name=fluxcd` and `meta.helm.sh/release-namespace=flux-system`.
  3. `vela addon upgrade fluxcd chartInstall=false installWith=vela`, which deletes the Application.
  4. `vela addon upgrade fluxcd chartInstall=true`, and Helm takes the objects over in place.
- Disabling deletes the Argo CD Application, and Argo CD deletes Flux with it, leaving the CRDs (with `keepCRDs`, the
  default) and an empty `flux-system` namespace.

**Don't pair it with the argocd addon on `installWith=flux`.** Each then runs the other. It works while both are up,
but neither addon can be disabled, as each depends on the other, and if both go down, neither can bring the other back.
The addons can't refuse it, as neither sees the other's parameters. To get out of it, put argocd back on
`installWith=vela` first (that reinstalls Argo CD, and its Applications stay), then disable the two as usual.
`vela addon disable --force` is no way out: disabling argocd that way removes Argo CD, so the Application that installed
Flux keeps Argo CD's finalizer for good and disabling fluxcd never finishes, while Flux runs on with nothing managing it.

Already running fluxcd, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already running
fluxcd?](/addons/catalog/fluxcd/already-running) has what the addon does with it, what it refuses, and how to hand it
over.

## Installing with the Flux Operator

`operator=true` installs Flux the way the Flux project itself recommends: the
[Flux Operator](https://fluxoperator.dev) from its OCI chart, then a `FluxInstance` named `flux` in the addon's
namespace, which the operator turns into Flux's controllers and CRDs and keeps up to date.

```shell
vela addon enable fluxcd operator=true
```

This installs the `flux-operator` chart `0.64.0` from `oci://ghcr.io/controlplaneio-fluxcd/charts`, then, once the
operator is running, the FluxInstance, as a second component of the addon's Application. The addon is healthy when the
FluxInstance reports `Ready`. The definitions, the crate and every other addon's `installWith=flux` work the same on
either route.

| | `operator=false` (default) | `operator=true` |
| --- | --- | --- |
| Chart | `flux2`, `version` | `flux-operator`, `operatorVersion` (exact: an OCI chart takes no range) |
| Flux version | the chart's, `2.10.0` | `fluxVersion`, `2.10.1` by default, or a range such as `2.10.x` for the operator to follow patch releases |
| Controllers | `onlyHelmComponents`, `notifications`, `sourceWatcher` | the same, as the FluxInstance's `components` |
| Images | `imageRegistry` and `imagePullSecrets` | the same, for the operator and for Flux |
| Pod settings and controller args | the chart's values | the FluxInstance's kustomize patches |
| Override | `values`, for the chart | `values` for the operator's chart; `fluxInstance` for the FluxInstance's spec |

Both overrides are hidden and unchecked, and win over what the parameters set.

The operator's chart ships its own CRDs (FluxInstance, FluxReport, ResourceSet, ResourceSetInputProvider) marked
`helm.sh/resource-policy: keep`. With `keepCRDs` on, the FluxInstance marks Flux's CRDs `fluxcd.controlplane.io/prune:
disabled`, so disabling the addon leaves them and every Flux object in place, as on the chart route. Disabling removes
the FluxInstance first, which uninstalls Flux's controllers, and the operator after it. With `keepCRDs=false` the
FluxInstance takes Flux's CRDs, and every Flux object, with it.

With `keepCRDs` on, a disable on this route takes about five minutes: the operator leaves Flux's CRDs, then waits for
them to go until its timeout. `vela addon disable` returns at once, while `addon-fluxcd` stays deleting until then, so
enable the addon again only once it is gone. Disabling leaves the operator's CRDs and the FluxReport `flux`.

To move a running install from one route to the other, see
[Switching to the Flux Operator](/addons/catalog/fluxcd/upgrading#switching-to-the-flux-operator).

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

## Sharing a source

A source of its own suits one component. When several Kustomizations or HelmReleases read the same place, add the
source once as a component and name it in each one's `sourceRef`. Besides `git-repository` and `oci-repository`, the
crate has `fluxcd/v1alpha1/helm-repository`, for a chart repository or an OCI registry of charts, and
`fluxcd/v1alpha1/bucket`, for S3-compatible storage, Google Cloud Storage or Azure Blob Storage:

```yaml
    - name: charts
      type: fluxcd/v1alpha1/helm-repository
      properties:
        url: https://charts.example.com
        secretRef: charts-creds
    - name: manifests
      type: fluxcd/v1alpha1/bucket
      properties:
        bucketName: manifests
        endpoint: minio.minio.svc:9000
        insecure: true
        secretRef: minio-creds
    - name: web
      type: fluxcd/v1alpha1/helm-release
      properties:
        chart: web
        version: ^2
        sourceRef:
          name: charts
    - name: platform
      type: fluxcd/v1alpha1/kustomization
      properties:
        sourceRef:
          kind: Bucket
          name: manifests
        path: ./platform
```

Credentials always come from a Secret in the Application's namespace, named by `secretRef`; on AWS, Azure and Google
Cloud, `provider` signs in with the cluster's cloud identity instead. A `helm-repository` with an `oci://` URL is ready
as soon as it exists: Flux reads the registry only when a HelmRelease pulls a chart from it, and Flux itself now
prefers an OCI chart as an `oci-repository` with `helmChart: true`, or `repoURL: oci://...` on the release.

## Updating images from Git

Flux's image automation watches a registry for new tags and commits the newest one back into the manifests in Git,
for a Kustomization to roll out. It takes three components, installed unless `onlyHelmComponents` is on:
`fluxcd/v1alpha1/image-repository` scans the registry, `fluxcd/v1alpha1/image-policy` picks the newest tag by a semver
range or by alphabetical or numerical order, and `fluxcd/v1alpha1/image-update-automation` writes it into the
repository and pushes:

```yaml
    - name: platform
      type: fluxcd/v1alpha1/git-repository
      properties:
        url: ssh://git@github.com/acme/platform
        secretRef: platform-deploy-key   # needs write access
    - name: podinfo
      type: fluxcd/v1alpha1/image-repository
      properties:
        image: ghcr.io/stefanprodan/podinfo
    - name: podinfo-policy
      type: fluxcd/v1alpha1/image-policy
      properties:
        imageRepositoryRef:
          name: podinfo
        semver: ^6
    - name: platform-images
      type: fluxcd/v1alpha1/image-update-automation
      properties:
        sourceRef:
          name: platform
        path: ./clusters/prod
        author:
          name: fluxcdbot
          email: fluxcdbot@users.noreply.github.com
```

The automation updates only the fields marked for a policy in the manifests, with a comment naming it:

```yaml
image: ghcr.io/stefanprodan/podinfo:6.9.1 # {"$imagepolicy": "apps:podinfo-policy"}
```

See Flux's [image automation guide](https://fluxcd.io/flux/guides/image-update/) for the markers and the commit
message template. To have a reviewer look at each change first, set `pushBranch` to a branch of its own and open pull
requests from it. The `image-policy` component reports the image it picked; the `image-update-automation` component
reports the last commit it pushed.

Three type names are longer than released VelaUX accepts, 31 characters: `fluxcd/v1alpha1/image-repository`,
`fluxcd/v1alpha1/image-update-automation` and `fluxcd/v1alpha1/artifact-generator`. VelaUX refuses to add a component
of those types until a release lifts the limit; Applications written in YAML, applied with `vela up` or `kubectl`, use
them today.

## Notifications and webhooks

The notification controller sends Flux's events out, and takes webhooks in. Its definitions are installed while it
runs, that is unless `notifications=false` or `onlyHelmComponents` is on. A `fluxcd/v1alpha1/provider` says where
events go, such as a Slack channel, an incident tool or commit statuses on a Git host, and a `fluxcd/v1alpha1/alert`
says which events go to it:

```yaml
    - name: slack
      type: fluxcd/v1alpha1/provider
      properties:
        type: slack
        channel: "#deploys"
        secretRef: slack-webhook   # its address key holds the webhook URL
    - name: on-call
      type: fluxcd/v1alpha1/alert
      properties:
        provider: slack
        severity: error
        eventSources:
          - kind: Kustomization
          - kind: HelmRelease
            name: podinfo
```

An event source with no `name` matches every object of its kind in the namespace. A `fluxcd/v1alpha1/receiver` works
the other way: a Git host or registry calls it on a push, and Flux reconciles the objects it names at once, instead of
on their next interval:

```yaml
    - name: github
      type: fluxcd/v1alpha1/receiver
      properties:
        type: github
        secretRef: webhook-token
        events: ["ping", "push"]
        resources:
          - kind: GitRepository
            name: platform
```

The component reports the webhook's path, `/hook/...`, once it is ready. The chart exposes the controller's
`webhook-receiver` Service inside the cluster only. To reach it from GitHub, set the chart's
`notificationController.webhookReceiver.ingress` through the [`values`](/addons/catalog/fluxcd/guide#parameters)
parameter, or put a load balancer of your own in front of it.

## Composing sources

With `sourceWatcher=true`, Flux runs its source watcher, and the crate adds `fluxcd/v1alpha1/artifact-generator`. A
generator copies files from several sources into new artifacts, ExternalArtifacts, which a Kustomization or HelmRelease
takes as its source like any other. It suits a chart from one repository with its values from another, or one
monorepo split into an artifact per app, so each reconciles only when its own files change:

```yaml
    - name: podinfo
      type: fluxcd/v1alpha1/artifact-generator
      properties:
        sources:
          - alias: chart
            kind: GitRepository
            name: podinfo
          - alias: env
            kind: GitRepository
            name: platform
        artifacts:
          - name: podinfo-prod
            copy:
              - from: "@chart/charts/podinfo/**"
                to: "@artifact/podinfo/"
              - from: "@env/prod/podinfo-values.yaml"
                to: "@artifact/podinfo/values.yaml"
                strategy: Merge
    - name: podinfo-release
      type: fluxcd/v1alpha1/helm-release
      properties:
        chart: podinfo
        sourceRef:
          kind: ExternalArtifact
          name: podinfo-prod
```

Copy a chart into a folder of the artifact, as here, not to its root: Helm refuses a chart at the root, naming a file
"outside the base directory". A Kustomization names an artifact the same way, with `sourceRef.kind: ExternalArtifact`. The generator reports the artifacts it
made. Flux's [ArtifactGenerator reference](https://fluxcd.io/flux/components/source/artifactgenerators/) covers the copy
rules.

## The verified addon's definitions

The addon also ships the definitions of the verified fluxcd addon, with their parameters unchanged: the `helm` and
`kustomize` components, and the `helm-labels`, `kustomize-patch`, `kustomize-json-patch` and `kustomize-strategy-merge`
traits, along with the `helm-repository` config template. They write the APIs Flux 2.10 serves, so Applications using
them, and the addons that install through `type: helm`, carry on unchanged. New Applications are better served by the
`fluxcd/v1alpha1` definitions, which name their parameters more plainly and report Flux's own status.
