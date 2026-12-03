---
title: Argo CD
---

The argocd addon installs [Argo CD](https://argo-cd.readthedocs.io), which syncs what is in Git repositories, Helm
chart repositories and OCI registries into the cluster and keeps it there. Application teams use it to deliver a chart
or a directory of manifests as one component; platform teams use it as the installer for other addons, which take
`installWith=argo` to install their chart through an Argo CD Application rather than KubeVela's own `helmchart`.

The addon's definitions are the `v1alpha1` API line of the `argocd` crate, so an Application names each in full, as
`argocd/v1alpha1/application`; the installed definition is `argocd-v1alpha1-application`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/argocd/).

Beside `application`, the line has `application-set` for one Application per Git directory or cluster,
`app-project` to limit what a team's Applications may do, and `repository` and `cluster` to register where Argo CD
syncs from and deploys to.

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

The addon needs KubeVela 1.12 or later, and Kubernetes 1.34 or later, the oldest Argo CD 3.6 is tested on. KubeVela's
own `helmchart` component installs Argo CD unless you have Flux do it (see
[Installing Argo CD with Flux](#installing-argo-cd-with-flux)).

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

Disabling also leaves the `argocd` namespace, with what the chart's hooks made (the `argocd-redis` Secret and the
`argocd-redis-secret-init` ServiceAccount, Role and RoleBinding), the `argocd-initial-admin-secret`, and every namespace
Argo CD created for an Application.

### Installing Argo CD with Flux

`installWith=flux` has Flux install the `argo-cd` chart through a HelmRelease in `vela-system`, in place of the
`helmchart` component. It needs the fluxcd addon 4.0.0 or later, which comes in as a dependency if it isn't enabled
already.

```shell
vela addon enable argocd installWith=flux
```

`installWith` takes `vela` or `flux`, never `argo`: Argo CD can't install itself. The release keeps its name, `argocd`
in the `argocd` namespace, on either installer. Moving a running Argo CD from `flux` back to `vela` reinstalls it:
Flux uninstalls the release and the `helmchart` component installs it again, so Argo CD is down for a short while. The
CRDs stay, so every Argo CD Application stays too, and Argo CD picks them up again once it is back. Disabling removes the
HelmRelease, and Flux uninstalls Argo CD, leaving the CRDs with `keepCRDs` on, as the `vela` installer does.

**Don't pair it with the fluxcd addon on `installWith=argo`.** Each then runs the other. It works while both are up,
but neither addon can be disabled, as each depends on the other, and if both go down, neither can bring the other back.
The addons can't refuse it, as neither sees the other's parameters. To get out of it, put this addon back on
`installWith=vela` first (fluxcd's move from `argo` back to `vela` is refused, as Helm won't take over what Argo CD
applied), then disable the two as usual. `vela addon disable --force` is no way out: disabling argocd that way removes Argo CD, so the Application that
installed Flux keeps Argo CD's finalizer for good and disabling fluxcd never finishes, while Flux runs on with nothing
managing it.

Already running argocd, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already running
argocd?](/addons/catalog/argocd/already-running) has what the addon does with it, what it refuses, and how to hand it
over.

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

The Argo CD Application goes into `argocd`, the addon's namespace, which is the only one Argo CD watches. A topology
policy with `namespace` set moves every component, this one too, into that namespace instead, where Argo CD never sees
the Application, and its deletion then waits on Argo CD's finalizer for good. Give such a policy no `namespace`, and
set `destination.namespace` on the component instead.

### KubeVela Applications in Git

When the source holds KubeVela Applications, Argo CD reads their health through a check the addon adds to `argocd-cm`
(`kubeVelaHealth`, on by default): `Healthy` once KubeVela runs the Application with every component healthy,
`Degraded` when a component is unhealthy or the workflow fails or is terminated, `Suspended` while the workflow is
suspended, and `Progressing` otherwise, including until KubeVela has reconciled the Application's latest spec. The
message names the unhealthy components, or the workflow's error. So an Argo CD Application of KubeVela Applications,
and anything that reads its health, such as a Kargo Stage, follows them. With `kubeVelaHealth=false`, Argo CD reports
a KubeVela Application healthy as soon as it exists.

## One Application per directory, or per cluster

`argocd/v1alpha1/application-set` writes an Argo CD ApplicationSet: its generators yield sets of parameters, and Argo
CD writes one Application from the template for each. This one delivers every directory under `apps/` into a
namespace of the same name:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: apps
  namespace: platform
spec:
  components:
    - name: apps
      type: argocd/v1alpha1/application-set
      properties:
        generators:
          - git:
              repoURL: https://github.com/argoproj/argo-cd
              revision: HEAD
              directories:
                - path: applicationset/examples/git-generator-directory/cluster-addons/*
        template:
          name: "{{.path.basename}}"
          repoURL: https://github.com/argoproj/argo-cd
          path: "{{.path.path}}"
          destination:
            namespace: "{{.path.basename}}"
```

The generators are `list` (elements you write), `git` (directories, or JSON and YAML files whose fields become
parameters), `clusters` (every cluster Argo CD knows, or the ones whose Secret carries `matchLabels`) and `matrix`,
which pairs every set from two of those. The template takes the same fields as `argocd/v1alpha1/application`, and
passes `{{...}}` through as written for Argo CD to fill. Templates are Go templates by default, `{{.path.basename}}`,
and a parameter the template names but no generator yields is an error; `goTemplate=false` switches to Argo CD's
older `{{path.basename}}` form. The component is healthy once Argo CD has generated every Application from the template;
otherwise its status carries Argo CD's error. That says nothing of whether they synced: Argo CD records each
Application's health on the ApplicationSet only with progressive syncs, and then a `Degraded` one makes the component
unhealthy. Otherwise, check them with `argocd app list`. Removing it deletes the Applications, and Argo CD deletes what they applied
unless the template sets `cascade=false`. With `preserveResourcesOnDeletion=true`, the Applications and what they
applied stay in place.

Quote a value that starts with `{{` in YAML, or it reads as a map.

## Projects

Every Argo CD Application belongs to a project, and the `default` project lets it sync anything to anywhere.
`argocd/v1alpha1/app-project` writes an AppProject that narrows that for a team:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: team-a-project
  namespace: platform
spec:
  components:
    - name: team-a
      type: argocd/v1alpha1/app-project
      properties:
        description: Team A's services
        sourceRepos:
          - https://github.com/my-org/team-a-*
        destinations:
          - server: https://kubernetes.default.svc
            namespace: team-a-*
        clusterResourceAllow:
          - group: ""
            kind: Namespace
        namespaceResourceDeny:
          - group: ""
            kind: ResourceQuota
        roles:
          - name: deployer
            policies:
              - p, proj:team-a:deployer, applications, sync, team-a/*, allow
            groups:
              - team-a
```

An Application then names it with `project: team-a`. Kinds without a namespace (CRDs, ClusterRoles, and the
Namespace Argo CD creates for an Application, which `createNamespace` does by default) are refused unless
`clusterResourceAllow` lists them; namespaced kinds are allowed unless `namespaceResourceDeny` lists them, or
`namespaceResourceAllow` narrows them. An AppProject reports nothing back, so the component is healthy as soon as it
exists.

Argo CD can't delete an Application whose project has gone: it holds the Application, and what it deployed, with the
error `appproject "team-a" not found`. So keep a project in an Application of its own, as above, and remove the
Applications that name it first.

## Repositories and their credentials

A public repository needs nothing registered. `argocd/v1alpha1/repository` registers one Argo CD should know by name,
scope to a project, reach through a proxy, or read as a Helm repository or OCI registry:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: repositories
  namespace: platform
spec:
  components:
    - name: team-a-config
      type: argocd/v1alpha1/repository
      properties:
        url: https://github.com/my-org/team-a-config
        project: team-a
    - name: charts
      type: argocd/v1alpha1/repository
      properties:
        url: oci://ghcr.io/my-org/charts
        type: oci
```

It writes the repository Secret Argo CD reads, in `argocd`, with no credentials in it, and takes none. Argo CD reads
credentials only from that Secret's own data, and whatever a component renders is kept in full in its Application and
ResourceTracker, so a password given to the component would sit in plain text in both. Credentials go in a credential
template instead: a `repo-creds` Secret you write in `argocd`, by hand or with a tool such as the External Secrets
Operator, whose `url` starts the repository's. Argo CD gives its credentials to every repository Secret under that URL
that has none of its own, so one template covers every repository in an organisation:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: my-org-creds
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: repo-creds
stringData:
  url: https://github.com/my-org
  type: git
  # username and password, sshPrivateKey, or the githubApp keys: see Argo CD's declarative setup
```

Argo CD's [declarative setup](https://argo-cd.readthedocs.io/en/release-3.6/operator-manual/declarative-setup/)
lists the keys a template takes. On Azure, `azureWorkloadIdentity=true` signs in to Azure DevOps or Azure Container
Registry as Argo CD's workload identity, with nothing stored.

The component is healthy once the Secret is written. Argo CD checks the connection only when an Application syncs
from the repository, so a wrong URL or missing credentials show on that Application.

## Clusters

`argocd/v1alpha1/cluster` registers a cluster Argo CD deploys to, signed in to with a cloud identity, so no credential
is stored anywhere:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: clusters
  namespace: platform
spec:
  components:
    - name: prod-eu
      type: argocd/v1alpha1/cluster
      properties:
        server: https://ABCDEF.gr7.eu-west-1.eks.amazonaws.com
        auth: aws
        aws:
          clusterName: prod-eu
          roleARN: arn:aws:iam::111122223333:role/argocd-deployer
        caData: LS0tLS1CRUdJTi...
        labels:
          env: prod
```

| `auth` | Signs in through | Argo CD needs |
| --- | --- | --- |
| `aws` | EKS, with `awsAuthConfig` | IRSA or EKS Pod Identity on its service accounts, and an access entry on the cluster for the role |
| `gcp` | GKE, with `argocd-k8s-auth gcp` | GKE Workload Identity for its service accounts |
| `azure` | AKS, with `argocd-k8s-auth azure` | Azure Workload Identity for its service accounts, with `azure.clientID` and `azure.tenantID` naming the identity |

Setting up that identity is Argo CD's side, through the chart's service account annotations in `values`: Argo CD's
[declarative setup](https://argo-cd.readthedocs.io/en/release-3.6/operator-manual/declarative-setup/) walks
through each. A cluster signed in to with a static bearer token or client certificate has no reference-based route in
Argo CD: the token sits in the cluster Secret's own data, so write that Secret yourself, or with the External Secrets
Operator, rather than through a component.

The cluster's name in Argo CD is the component's, unless `name` gives another; an `argocd/v1alpha1/application`
deploys to it with `destination.name`. `labels` go on the cluster Secret, where an ApplicationSet's `clusters`
generator selects on them. `namespaces` limits Argo CD to those namespaces on the cluster. The component is healthy
once the Secret is written; Argo CD connects when an Application deploys there.
