# Flux (experimental)

Installs [Flux](https://fluxcd.io) from the Flux community's `flux2` chart with the built-in `helmchart` component, on
every cluster, or the ones `clusters` names, or with `operator=true` from the Flux Operator and a `FluxInstance`.
Other addons need it when they are set to `installWith=flux`, which asks for Flux 2.3 or later; this addon installs
Flux 2.10.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable fluxcd                            # Flux 2.10.0 (chart 2.20.0)
vela addon enable fluxcd onlyHelmComponents=true    # the source and helm controllers alone
vela addon enable fluxcd operator=true              # the Flux Operator 0.64.0 and Flux 2.10.1
```

| Definition | Type | What it is |
| --- | --- | --- |
| `fluxcd/v1alpha1/helm-release` | Component | A HelmRelease, from a chart repository or OCI registry it adds a source for, or a source you have |
| `fluxcd/v1alpha1/kustomization` | Component | A Kustomization, from a Git repository or OCI artifact it adds a source for, or a source you have |
| `fluxcd/v1alpha1/git-repository` | Component | A GitRepository to share by `sourceRef` |
| `fluxcd/v1alpha1/oci-repository` | Component | An OCIRepository to share by `sourceRef` |
| `fluxcd/v1alpha1/helm-repository` | Component | A HelmRepository (https or OCI) to share by `sourceRef` |
| `fluxcd/v1alpha1/bucket` | Component | A Bucket (S3-compatible, GCS or Azure Blob) to share by `sourceRef` |
| `fluxcd/v1alpha1/image-repository`, `image-policy`, `image-update-automation` | Component | Image automation: scan a registry, pick the newest tag, commit it to Git. Not with `onlyHelmComponents` |
| `fluxcd/v1alpha1/provider`, `alert`, `receiver` | Component | Notifications out and webhooks in. Not with `onlyHelmComponents` or `notifications=false` |
| `fluxcd/v1alpha1/artifact-generator` | Component | Artifacts composed from other sources, with `sourceWatcher=true` |
| `helm`, `kustomize` | Component | The verified fluxcd addon's, unchanged in their parameters |
| `helm-labels`, `kustomize-patch`, `kustomize-json-patch`, `kustomize-strategy-merge` | Trait | The same |

The new definitions are the `v1alpha1` API line of the `fluxcd` crate, so an Application names them in full, as
`type: fluxcd/v1alpha1/helm-release`. The verified addon's definitions keep their names, so Applications and addons
using `type: helm` carry on.

**This addon shares its name with the verified fluxcd addon (3.x).** Its version, 4.0.0, is above every 3.x, so with
the experimental registry added, `vela addon upgrade fluxcd` and an addon depending on fluxcd take it. With
`migration.enabled=true` an upgrade takes a running 3.x install over in place: see
[the docs](docs/upgrading.md#upgrading-from-3x).

Needs KubeVela 1.12 or later. Installing Flux needs Kubernetes 1.35.2 or later, the oldest Flux 2.10 supports;
`chartInstall=false` installs the definitions alone on an older cluster. `installWith=argo` has Argo
CD install Flux, with the argocd addon 1.0.0 or later as a dependency; `flux` isn't offered, as Flux can't install
itself. Don't pair `argo` with the argocd addon on `installWith=flux`: each then runs the other, and neither can be
disabled until argocd goes back to `vela`. See [the docs](docs/index.md#installing-flux-with-argo-cd).

`version` is an exact `flux2` chart version, at `2.17.0` (Flux 2.7) or later, or a range within one major.

With `operator=true`, `operatorVersion` is the exact `flux-operator` chart version and `fluxVersion` the Flux version
the FluxInstance asks for, exact or a range such as `2.10.x`. A running install switches between the two routes in
place with `migration.enabled=true`: see [the docs](docs/upgrading.md#switching-to-the-flux-operator).

## Tests

```shell
vela def test experimental/addons/fluxcd/tests
```
