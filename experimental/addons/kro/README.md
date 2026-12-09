# kro (experimental)

Installs [kro](https://kro.run), the Kube Resource Orchestrator, from the project's OCI chart, after a Job applies the
release's CRDs, into `kro-system`, on every cluster, or the ones `clusters` names. A ResourceGraphDefinition declares a
new Kubernetes API, and kro creates and manages a group of resources for each instance of it.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kro                              # kro 0.10.0, with its CRDs
vela addon enable kro controllerAccess=aggregation # kro manages only what labelled ClusterRoles grant
vela addon enable kro installWith=flux             # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `kro/v1alpha1/rgd` | Component | A ResourceGraphDefinition: a new API from a schema, and the resources each instance gets |
| `kro/v1alpha1/instance` | Component | An instance of any kind an RGD made, with its spec |

The definitions are the `v1alpha1` API line of the `kro` crate, so an Application names each in full, as
`type: kro/v1alpha1/instance`.

Needs KubeVela 1.12 or later, and Kubernetes 1.35 or later for kro's chart (`chartInstall=false` installs the
definitions alone on an older cluster). `version` is an exact kro version within 0.10, at `0.10.0` or later, with or
without the `v`. The CRDs come from that release's tag in kro's GitHub repository, applied by a Job before the chart on
every install and upgrade, so each cluster needs to reach `raw.githubusercontent.com`, or a mirror named in `crdsURL`.
Disabling the addon leaves the CRDs, and every RGD, instance and resource kro made.

See [docs/index.md](docs/index.md) for the guide.

## Tests

```shell
vela def test experimental/addons/kro/tests
```
