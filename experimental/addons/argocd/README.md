# Argo CD (experimental)

Installs [Argo CD](https://argo-cd.readthedocs.io) from the Argo project's `argo-cd` chart with the built-in
`helmchart` component, into `argocd`, on every cluster, or the ones `clusters` names. Other addons need it when they
are set to `installWith=argo`, which writes their Argo CD Applications into `argocd`.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable argocd                    # Argo CD 3.6.3 (chart 10.20.2)
vela addon enable argocd dex=true           # with Dex, for signing in through an identity provider
```

| Definition | Type | What it is |
| --- | --- | --- |
| `argocd/v1alpha1/application` | Component | An Argo CD Application: a chart, or a directory in Git, synced into a namespace |
| `argocd/v1alpha1/application-set` | Component | An Argo CD ApplicationSet: one Application per Git directory, file, cluster or list item |
| `argocd/v1alpha1/app-project` | Component | An Argo CD AppProject: the repositories, destinations and kinds a team's Applications may use |
| `argocd/v1alpha1/repository` | Component | A repository Argo CD syncs from, with credentials from a `repo-creds` Secret, never inline |
| `argocd/v1alpha1/cluster` | Component | A cluster Argo CD deploys to, signed in to with an EKS, GKE or AKS workload identity |

The definitions are the `v1alpha1` API line of the `argocd` crate, so an Application names each in full, as
`type: argocd/v1alpha1/application`.

This replaces the experimental argocd 0.1.0, which applied Argo CD 2.3's manifests as raw resources and shipped
definitions of its own; none of them carries over. An upgrade from 0.1.0 takes its install over in place with
`migration.enabled=true`, keeping the CRDs and every Argo CD Application: see Upgrading from 0.1.0 in `docs/upgrading.md`.

Needs KubeVela 1.12 or later and Kubernetes 1.34 or later, the oldest Argo CD 3.6 is tested on. `installWith=flux` has
Flux install Argo CD, with the fluxcd addon 4.0.0 or later as a dependency; `argo` isn't offered, as Argo CD can't
install itself. Don't pair `flux` with the fluxcd addon on `installWith=argo`: each then runs the other, and neither can
be disabled until this addon goes back to `vela`. See [the docs](docs/index.md#installing-argo-cd-with-flux).

`version` is an exact `argo-cd` chart version, at `8.0.0` (Argo CD 3.0) or later, or a range within one major.

## Tests

```shell
vela def test experimental/addons/argocd/tests
```
