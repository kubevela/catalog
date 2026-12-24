# gitea (experimental)

Installs [Gitea](https://about.gitea.com), a self-hosted Git service, from the project's chart at
`https://dl.gitea.com/charts`, into the `gitea` namespace, on the hub, or the clusters `clusters` names. One pod, on
SQLite or a database you run, with its data on a volume the addon keeps when it is disabled. Workflow steps make
repositories, webhooks and deploy keys through Gitea's API.

It's in the catalog's experimental registry, which the first line adds. The admin account comes from the Secret
`gitea-admin` in `vela-system`, which the addon copies into `gitea`. Make it first to choose the password, or let the
addon generate one.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
kubectl create secret generic gitea-admin -n vela-system \
  --from-literal=username=gitea_admin --from-literal=password="$(openssl rand -base64 24)"   # optional
vela addon enable gitea                            # Gitea 1.27.3 on chart 12.7.0, inside the cluster only
vela addon enable gitea expose=ingress host=git.example.com   # reached through an Ingress
vela addon enable gitea installWith=flux           # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `gitea/v1alpha1/repository` | WorkflowStep | Makes a repository, and its organisation, when missing, optionally seeded once from a public clone URL |
| `gitea/v1alpha1/webhook` | WorkflowStep | Adds a webhook to a repository when none sends to its URL |
| `gitea/v1alpha1/deploy-key` | WorkflowStep | Adds a deploy key to a repository when none has its title |

| Config template | Scope | What it holds |
| --- | --- | --- |
| `gitea-admin` | system, sensitive | The admin account's username and password, as the Secret `adminSecret` names, copied into `gitea`; once the addon is enabled, another way to make that Secret |
| `gitea-access` | project | Gitea's URL, a username and an access token, which the steps authenticate with |

The steps are the `v1alpha1` API line of the `gitea` crate, so an Application names each in full, as
`type: gitea/v1alpha1/repository`. Each checks before it writes and never changes or deletes what exists.

Needs KubeVela 1.12 or later. Registration and SSH are off, and the chart's own PostgreSQL and Valkey subcharts are
never installed. Passwords and tokens in `values` are refused, since KubeVela would keep them in plain text. `version` is
the chart's, exact or a range within major 12 at `12.7.0` or later. Disabling the addon leaves Gitea's volume, and every
repository on it, unless `keepData=false`, plus the `gitea-admin` Config and the `gitea` namespace.

See [docs/index.md](docs/index.md) for the guide.

## Tests

```shell
vela def test experimental/addons/gitea/tests
```
