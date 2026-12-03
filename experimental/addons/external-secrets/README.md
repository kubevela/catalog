# External Secrets (experimental)

Installs the [External Secrets Operator](https://external-secrets.io) from its chart, after a Job applies the
release's CRDs, into `external-secrets`, on every cluster, or the ones `clusters` names. ESO keeps Kubernetes Secrets in
step with a secret store outside the cluster (AWS, Azure, Google Cloud, Vault, OpenBao, 1Password and some forty
more), so an Application says which secrets it needs and never holds one.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable external-secrets                                                     # ESO 2.15.0, with its CRDs
vela addon enable external-secrets certificates=cert-manager issuer.name=platform-ca   # the webhook's certificate from cert-manager
vela addon enable external-secrets installWith=flux                                    # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `external-secrets/v1alpha1/store` | Component | A SecretStore or ClusterSecretStore: where secrets come from, for any provider ESO supports |
| `external-secrets/v1alpha1/external-secret` | Component | A Secret kept in step with a store, in one namespace or many |
| `external-secrets/v1alpha1/password` | Component | A random password, made once and kept, or rotated |
| `external-secrets/v1alpha1/push-secret` | Component | A Secret's keys written into one or more stores |
| `external-secrets/v1alpha1/secret-env` | Trait | Secrets from a store in a workload's environment or files |
| `external-secrets/v1alpha1/sync-secret` | Workflow step | Has ESO sync now, and waits until it has |

The definitions are the `v1alpha1` API line of the `external-secrets` crate, so an Application names each in full, as
`type: external-secrets/v1alpha1/store`. The `external-secrets-credentials` config template holds the keys or tokens a
store signs in with, so none is written into an Application.

Needs KubeVela 1.12 or later, and Kubernetes 1.34 or later for ESO's chart (`chartInstall=false` installs the
definitions alone on an older cluster). `version` is an exact ESO version within 2, at `2.7.0` or later; upgrade one
minor at a time, as ESO asks. The CRDs come from that release's tag in ESO's GitHub repository, applied by a Job before
the chart on every install and upgrade, so each cluster needs to reach `raw.githubusercontent.com`, or a mirror named in
`crdsURL`. Delete the Applications using ESO's kinds before disabling the addon, since the webhook refuses their deletes
once it's gone; disabling leaves the CRDs, and every store, ExternalSecret and Secret.

See [docs/index.md](docs/index.md) for the guide.

## Tests

```shell
vela def test experimental/addons/external-secrets/tests
```
