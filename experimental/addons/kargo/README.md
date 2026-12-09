# kargo (experimental)

Installs [Kargo](https://github.com/akuity/kargo), Akuity's continuous promotion engine, from the project's OCI chart into `kargo`, on
the hub, or the clusters `clusters` names. A Warehouse watches image repositories, Git repositories and charts, and
makes Freight of each new set of versions it finds; Stages take that Freight in turn and promote it, typically by
writing it into Git for Argo CD to sync.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kargo                                    # Kargo 1.12.8, certificates from the cert-manager addon
vela addon enable kargo certificates=existing-cert-manager # a cert-manager you already run
vela addon enable kargo expose=ingress host=kargo.example.com
```

Kargo's admin account reads its password hash and token signing key from the Secret `kargo-admin` in `vela-system`,
which a Job copies into `kargo`, so neither passes through an Application. Make it before enabling to choose the
password, or let the addon generate one (read it with `kubectl -n kargo get secret kargo-admin-generated`):

```shell
kubectl create secret generic kargo-admin -n vela-system \
  --from-literal=ADMIN_ACCOUNT_PASSWORD_HASH="$(htpasswd -bnBC 10 "" 'a-good-password' | tr -d ':\n')" \
  --from-literal=ADMIN_ACCOUNT_TOKEN_SIGNING_KEY="$(openssl rand -base64 48 | tr -d '=+/' | head -c 32)"
```

| Definition | Type | What it is |
| --- | --- | --- |
| `kargo/v1alpha1/project` | Component | A Kargo Project, named for the Application's namespace, with its promotion policies and webhook receivers |
| `kargo/v1alpha1/warehouse` | Component | A Warehouse: the images, Git repositories and charts to make Freight from |
| `kargo/v1alpha1/stage` | Component | A Stage: where its Freight comes from, and how it is promoted (steps, a task, or the gitops preset) |
| `kargo/v1alpha1/pipeline` | Component | A Warehouse and an ordered chain of Stages in one component |
| `kargo/v1alpha1/promotion-task` | Component | A PromotionTask: promotion steps a Stage of the Project runs as one |
| `kargo/v1alpha1/cluster-promotion-task` | Component | A ClusterPromotionTask: the same, for every Project |
| `kargo/v1alpha1/authorized-stage` | Trait | Lets a Stage update the Argo CD Application it is attached to |
| `kargo/v1alpha1/freight` | Source | The Freight a Stage has now, for a component to deploy |
| `kargo/v1alpha1/wait-for-freight` | Workflow step | Waits until a Stage has the newest Freight, verified |

| Config template | Scope | What it writes |
| --- | --- | --- |
| `kargo-admin` | System | The Secret `adminSecret` names, in `vela-system`, copied into `kargo`: the admin account's password hash and token signing key; once the addon is enabled, another way to make that Secret |
| `kargo-credentials` | Project | Credentials for a Git repository, image registry or chart repository, as the labelled Secret Kargo reads |

The definitions are the `v1alpha1` API line of the `kargo` crate, so an Application names each in full, as
`type: kargo/v1alpha1/stage`.

Needs KubeVela 1.12 or later and Kubernetes 1.29 or later. `version` is a Kargo release within major 1, at `1.12.0` or
later. By default the cert-manager addon (3.0.0 or later) issues Kargo's certificates; `certificates` takes a
cert-manager you already run, or TLS Secrets of your own. The Argo CD integration is on, and needs Argo CD running
before Kargo starts. Disabling the addon leaves the CRDs, every Project, Warehouse, Stage and Freight, and the
`kargo-shared-resources` and `kargo-system-resources` namespaces.

See [docs/index.md](docs/index.md) for the guide.

## Tests

```shell
vela def test experimental/addons/kargo/tests
```

The step and source cases run against a local API server, so they need envtest's binaries, named by
`KUBEBUILDER_ASSETS`.
