---
title: Kargo
---

The kargo addon installs [Kargo](https://github.com/akuity/kargo), Akuity's continuous promotion engine. Kargo moves
new versions of an application through a line of environments. A Warehouse watches image repositories, Git
repositories and charts, and each new set of versions it finds becomes a piece of Freight. Stages, one per environment,
take that Freight in turn, from the Warehouse or from the stages before them, and promote it, usually by writing the
new versions into Git and having Argo CD sync them. Each Stage can verify what it promoted before the next one takes
it.

The addon ships definitions for Kargo's resources, so a Project, its Warehouses and its Stages are components of a
KubeVela Application, along with a trait for Argo CD Applications that Kargo updates, a source that reads a Stage's
Freight, and a workflow step that waits for it. They are the `v1alpha1` API line of the `kargo` crate, so an
Application names each one in full, as `kargo/v1alpha1/stage`; the installed definition is `kargo-v1alpha1-stage`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/kargo/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kargo
```

This installs Kargo `1.12.8` from the project's chart in its OCI registry, `oci://ghcr.io/akuity/kargo-charts`, into
the `kargo` namespace on the hub. `clusters` installs it on the named clusters instead. The addon needs KubeVela 1.12
or later and Kubernetes 1.29 or later.

By default the addon also enables the cert-manager addon, 3.0.0 or later, which issues Kargo's TLS certificates; see
[Certificates](#certificates) for the other choices.

Kargo's Argo CD integration is on, and Kargo looks for Argo CD in the `argocd` namespace when it starts. Install Argo CD
first, with the argocd addon or any other way, or restart Kargo's controller once it is running:

```shell
kubectl -n kargo rollout restart deployment kargo-controller
```

`version` takes a Kargo release within major 1, at `1.12.0` or later: the definitions are written against Kargo 1.12's
API. With the default installer it is exact, as the chart comes from an OCI registry, which the `helmchart` component
reads by exact tag; with Flux or Argo CD it may be a range, such as `~1.12.8`.

### The admin account

Kargo's admin account signs in with a password, and Kargo signs the admin's tokens with a key. Both come from the
Secret `adminSecret` names, `kargo-admin` by default. The addon never writes them itself: KubeVela records everything an
Application applies in its ResourceTracker, so a credential set through the addon's parameters would sit there in plain
text. The addon refuses `values.api.adminAccount.passwordHash` and `values.api.adminAccount.tokenSigningKey` for the
same reason.

Instead, make the Secret yourself in `vela-system`, before or after enabling the addon, by hand or with whatever
already writes your Secrets (GitOps, Sealed Secrets, External Secrets). It needs the keys `ADMIN_ACCOUNT_PASSWORD_HASH`,
a bcrypt hash, and `ADMIN_ACCOUNT_TOKEN_SIGNING_KEY`, 32 characters or more:

```shell
kubectl create secret generic kargo-admin -n vela-system \
  --from-literal=ADMIN_ACCOUNT_PASSWORD_HASH="$(htpasswd -bnBC 10 "" 'a-good-password' | tr -d ':\n')" \
  --from-literal=ADMIN_ACCOUNT_TOKEN_SIGNING_KEY="$(openssl rand -base64 48 | tr -d '=+/' | head -c 32)"
```

Once the addon is enabled, its `kargo-admin` config template is another way to make the same Secret: VelaUX's Configs
page, whose Generate buttons make both in the browser (the password is shown once to copy, and only its bcrypt hash
goes in the Config), or `vela config create kargo-admin --template kargo-admin passwordHash=... tokenSigningKey=...`.

Skip the Secret and the addon makes one for you, with a random password. Kargo's chart reads every key of the admin
Secret into its API server's environment, so the password itself goes in a second Secret, `kargo-admin-generated`, which
Kargo never reads. Sign in with:

```shell
kubectl -n kargo get secret kargo-admin-generated -o jsonpath='{.data.password}' | base64 -d
```

Kargo reads the Secret from the `kargo` namespace, so a Job the addon runs copies it there, and Kargo's API server
starts once the copy is in place. The Job reads that one Secret and writes it straight to `kargo`, so the credentials
never pass through KubeVela, and the copy goes when the chart does. A Secret of that name you made in `kargo` yourself
is used as it is and never overwritten. On `clusters` other than the hub, the Secret has to be in each cluster's
`vela-system` too, or each cluster generates its own.

What the copy Job, `kargo-admin-copy`, may do:

- **Read one Secret.** In `vela-system` it may read only the Secret `adminSecret` names, nothing else there.
- **Write Secrets in `kargo`.** Kubernetes RBAC can't limit `create` to one name, so its account may create any Secret
  in the `kargo` namespace; updating is limited to the admin Secret's name and its generated one. Its Role and binding
  come with the chart and go with it.
- **Check the keys.** A Secret in `vela-system` without both keys isn't copied: the Job's log names the missing one, and
  it checks again every 10 seconds until you add it.
- **Generate when there's nothing to copy.** With no Secret in either namespace, it writes the generated account into
  `kargo`, making the hash with `htpasswd` in an init container. To set your own later, make the Secret in
  `vela-system` and run `vela workflow restart addon-kargo -n vela-system`: the Job runs again and copies yours over
  the generated one.
- **Run briefly.** It runs when the addon is enabled and again whenever `adminSecret` changes, and exits as soon as the
  Secret is in place.
- **Step aside for your own Secret.** A Secret of that name you make in `kargo` yourself works without the copy: the
  Job sees it wasn't copied, leaves it alone and exits.

To change the password, make a second Secret, then point the addon at it. The new name is a new copy, and Kargo
restarts onto it:

```shell
kubectl create secret generic kargo-admin-2 -n vela-system \
  --from-literal=ADMIN_ACCOUNT_PASSWORD_HASH=... --from-literal=ADMIN_ACCOUNT_TOKEN_SIGNING_KEY=...
vela addon upgrade kargo adminSecret=kargo-admin-2
```

A new signing key signs out every admin session. `adminAccount=false` turns the admin account off, for an installation
that signs in through [OIDC](#signing-in-through-oidc) alone.

### Admin credentials from a secret store

With `secretSource=external-secrets`, the password hash and the token signing key come from a store you already run
instead of a Secret in `vela-system`. The addon then makes an ExternalSecret that keeps the Secret `adminSecret` names in `kargo`, and
runs no copy Job. It needs the [external-secrets](/addons/catalog/external-secrets) addon 1.0.0 or later, which
`vela addon enable` installs first, and a store on every cluster Kargo goes to, the hub alone by default.
`adminCredentials.key` is where they sit in the store, with `passwordHash` and `tokenSigningKey` as its properties
unless `passwordHashProperty` and `tokenSigningKeyProperty` say otherwise:

```shell
vela addon enable kargo secretSource=external-secrets secretStore.name=platform adminCredentials.key=kargo/admin
```

`secretStore.kind` is `ClusterSecretStore` by default; a `SecretStore` has to be in `kargo`. External Secrets reads the
store again every `secretStore.refreshInterval`, an hour by default. Kargo's API server reads the Secret as it starts,
so a rotated password or key applies once it restarts:

```shell
kubectl -n kargo rollout restart deployment/kargo-api
```

The ExternalSecret goes in with the chart, into the namespace it makes, so it works the same with Flux and Argo CD,
and goes with the chart on disable, its Secret with it. Switching `secretSource` on a running addon changes the Secret
in place either way; restart the API server as above to take it.

### Certificates

Kargo's API server, its Kubernetes webhooks server and its external webhooks server each serve TLS. `certificates`
says where their certificates come from:

| `certificates` | Certificates from | The addon |
| --- | --- | --- |
| `cert-manager-addon` (the default) | cert-manager, from the cert-manager addon | enables the cert-manager addon, 3.0.0 or later, when it is missing |
| `existing-cert-manager` | a cert-manager you already run | needs cert-manager running, and enables nothing |
| `own-secrets` | TLS Secrets you create in `kargo` before enabling | needs no cert-manager |

With either cert-manager choice, the chart's own self-signed issuer makes the certificates, and cert-manager injects
its CA into Kargo's admission webhooks.

With `own-secrets`, create these Secrets, of type `kubernetes.io/tls`, in the `kargo` namespace first:

| Secret | For |
| --- | --- |
| `kargo-api-cert` | the API server, for the host its clients reach it at |
| `kargo-webhooks-server-cert` | the Kubernetes webhooks server, for `kargo-webhooks-server.kargo.svc` |
| `kargo-external-webhooks-server-cert` | the external webhooks server, which Git hosts and registries call |
| `kargo-api-ingress-cert` | the Ingress, with `expose=ingress` and no `ingress.tlsSecret` |

The Kubernetes API server must trust the webhooks server's certificate, so give the PEM of the CA that signed
`kargo-webhooks-server-cert` as `caBundle`. Leave it out only when a CA the API server already trusts signed it.

```shell
vela addon enable kargo certificates=own-secrets caBundle="$(cat ca.crt)"
```

### Reaching the UI

The UI and the API are served together, by the `kargo-api` Service. By default it is cluster-internal, so port-forward
to it:

```shell
kubectl -n kargo port-forward svc/kargo-api 8443:443
```

`host` is the name the UI is reached at, which Kargo uses for its links and sign-in redirects. `expose` makes it
reachable from outside the cluster:

| `expose` | Reached through |
| --- | --- |
| `cluster-ip` (the default) | a port-forward |
| `node-port` | a NodePort Service |
| `load-balancer` | a LoadBalancer Service |
| `ingress` | an Ingress for `host`, with `ingress.className`, `ingress.annotations` and `ingress.tlsSecret` |

```shell
vela addon enable kargo expose=ingress host=kargo.example.com ingress.className=nginx
```

### Signing in through OIDC

`oidc` signs people in through an OpenID Connect identity provider, and maps their claims onto Kargo's roles: `admins`,
`projectCreators`, `users` and `viewers`, each a map of claim name to the values that grant it:

```yaml
oidc:
  issuerURL: https://login.example.com
  clientID: kargo
  cliClientID: kargo-cli
  admins:
    groups: ["platform"]
  users:
    groups: ["developers"]
```

### What disabling leaves

Disabling the addon never deletes Kargo's CRDs, so every Project, Warehouse, Stage, Freight and Promotion stays, with
nothing reconciling them; `keepCRDs=false` lets the CRDs go with the release, and every resource of theirs with them.
It also keeps the `kargo-shared-resources` and `kargo-system-resources` namespaces, and the credentials in them;
`keepSharedNamespaces=false` lets them go. Each Project's namespace stays as long as its Project does.

With `installWith=flux`, Helm deletes Kargo's controllers before the `kargo-controller` ServiceAccount, whose
finalizer only Kargo's management controller removes. The disable finishes once Flux gives up waiting, five minutes on,
and leaves the ServiceAccount behind, deleting; release it with:

```shell
kubectl -n kargo patch serviceaccount kargo-controller --type=merge -p '{"metadata":{"finalizers":null}}'
```

To remove everything once you are done with it, on each cluster the addon ran on:

```shell
kubectl delete projects.kargo.akuity.io --all
kubectl get crd -o name | grep kargo.akuity.io | xargs kubectl delete
kubectl delete namespace kargo kargo-shared-resources kargo-system-resources
```

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing. Both read the chart from its OCI
registry, so `version` may be a range there.

```shell
vela addon enable kargo installWith=flux version=~1.12.8
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kargo/parameters) page. A parameter
left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no parameter, the
hidden `values` parameter passes chart values as they are, as in Kargo's
[chart values](https://github.com/akuity/kargo/blob/main/charts/kargo/values.yaml). They override what the parameters
set. Nothing checks them, so use it at your own risk.

`replicas` scales the API server and both webhooks servers; `highAvailability` adds a PodDisruptionBudget to each, and
needs `replicas` of 2 or more. `monitoring` exposes the controllers' and the webhooks server's metrics with
ServiceMonitors, and needs the Prometheus operator's CRDs. `gitClient` sets who Kargo commits as, and a Secret holding
a GPG key to sign its commits with.

Already running kargo, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already running
kargo?](/addons/catalog/kargo/already-running) has what the addon does with it, what it refuses, and how to hand it
over.

## A Project

A Kargo Project is a namespace holding a team's Warehouses, Stages and Freight, and the credentials their promotions use.
Write one Application per Project, in the Project's namespace: `kargo/v1alpha1/project` names the Project for the
Application's namespace by default, and every other definition puts its resources in that namespace.

Kargo takes over an existing namespace only when it carries the label `kargo.akuity.io/project: "true"`, so create the
namespace with it before the Application:

```shell
kubectl create namespace shop
kubectl label namespace shop kargo.akuity.io/project=true
```

The Project then carries `kargo.akuity.io/keep-namespace`, so deleting it leaves the namespace, and the Application in
it, in place. A Project with another `name` makes a namespace of its own, which Kargo deletes with the Project.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-kargo
  namespace: shop
spec:
  components:
    - name: shop
      type: kargo/v1alpha1/project
      properties:
        promotionPolicies:
          - stage: dev
```

`promotionPolicies` name the stages that promote new Freight on their own as it arrives; the rest wait for someone to
promote it. `webhookReceivers` give Git hosts and registries an endpoint to call on a push, so Warehouses look for new
versions at once rather than at their interval.

## Repository credentials

Kargo reads the credentials for a Git repository, an image registry or a chart repository from Secrets labelled
`kargo.akuity.io/cred-type`, in the Project's namespace, or in `kargo-shared-resources` for every Project. The addon's
`kargo-credentials` config template writes one, so the token never passes through an Application:

```shell
vela config create deploy-repo --template kargo-credentials -n shop \
  type=git repoURL=https://gitea.example.com/shop/deploy.git username=kargo password="$GITEA_TOKEN"
```

Create one Config per repository, or one whose `repoURL` is a regular expression, with `repoURLIsRegex=true`, for all of
a host's. `type` is `git`, `image` or `helm`. Git repositories are reached over https: Kargo is dropping SSH URLs, and
the definitions refuse them.

Kargo sends credentials over HTTPS only. For a Git server or registry on plain HTTP, such as the gitea addon's in the
cluster, enable the addon with `credentialsOverHTTP=true`; without it, a push fails with `could not read Username`.

## A pipeline

`kargo/v1alpha1/pipeline` writes a Warehouse and a line of Stages in one component: each stage takes Freight from the
one before it, the first from the Warehouse. `after` names other stages to take it from, for a fan-out or a fan-in, and
an empty `after` takes it straight from the Warehouse.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-kargo
  namespace: shop
spec:
  components:
    - name: shop
      type: kargo/v1alpha1/pipeline
      properties:
        warehouse:
          subscriptions:
            - name: web
              image:
                repoURL: ghcr.io/example/shop
                constraint: ^1.0.0
        promotion:
          gitops:
            repoURL: https://gitea.example.com/shop/deploy.git
            path: envs/${{ ctx.stage }}/app.yaml
            update: vela-app
            images:
              - repoURL: ghcr.io/example/shop
                component: 0
            argoCDApp: shop-${{ ctx.stage }}
        stages:
          - name: dev
          - name: staging
          - name: prod
            soakTime: 1h
```

The component is healthy once Kargo has reconciled the Warehouse and every Stage, and its message names the newest
Freight and what each stage has. `kargo/v1alpha1/warehouse` and `kargo/v1alpha1/stage` write the same resources one at a
time, for a shape the pipeline doesn't fit.

### How a stage promotes

`promotion` says what a promotion does, the same on a pipeline or a single stage. It takes one of three:

| `promotion` sets | A promotion |
| --- | --- |
| `gitops` | clones `repoURL`, writes the Freight's images into `path`, commits and pushes, then has Argo CD sync `argoCDApp` |
| `steps` | runs Kargo's [promotion steps](https://docs.kargo.io/user-guide/reference-docs/promotion-steps/) as written, each with `uses` or `task` |
| `task` | runs a PromotionTask, or a ClusterPromotionTask, with values for its vars |

The `gitops` preset writes images three ways, by `update`: `kustomize` sets them in a kustomization's directory,
`vela-app` writes them into a component property of a KubeVela Application in Git (`property`, `image` by default, of
component number `component`), and `helm-values` writes them into a key of a values file. `writeBranch` pushes to a
branch of the stage's own instead, and `pullRequest` opens a pull request and waits for it to merge. Kargo works out
which Git host it is talking to from the host name (one containing `github`, `gitlab` or `gitea`, or Azure DevOps's own), so
for a host named otherwise, such as a Gitea at `git.example.com`, set `pullRequestProvider` to `azure`, `bitbucket`,
`gitea`, `github` or `gitlab`.

The stage's health is its Argo CD Application's. With `writeBranch` it is also pinned to the stage's commit, so the
stage is healthy only once Argo CD runs it; in a pipeline, `writeBranch: env/${{ ctx.stage }}` gives each stage a
branch. Stages sharing a branch aren't pinned: each later promotion moves Argo CD past the commits before it, and
Kargo would read every earlier stage as unhealthy.

Kargo updates an Argo CD Application only when the Application names the Stage that may: attach
`kargo/v1alpha1/authorized-stage` to it.

```yaml
- name: shop-prod
  type: argocd/v1alpha1/application
  properties:
    repoURL: https://gitea.example.com/shop/deploy.git
    path: envs/prod
  traits:
    - type: kargo/v1alpha1/authorized-stage
      properties:
        stage: prod
```

A Stage is healthy once Kargo has reconciled it. Whether its Freight is healthy, verified, or failed to promote is
Kargo's to act on, so it is in the message and the details rather than the health: `Freight f7e3a1c0d9b8: unhealthy:
Argo CD Application shop-prod is Degraded`. A Stage Kargo can't reconcile, or that is stalled, is not healthy.

## Reading a Stage's Freight

The `kargo/v1alpha1/freight` source reads the Freight a Stage has now, so a component can deploy it straight from
Kargo, without Git in between:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: release
      type: kargo/v1alpha1/freight
      autoUpdate: true
      properties:
        stage: prod
  components:
    - name: shop
      type: webservice
      properties:
        image: '$(has(source.release.images.web.reference) ? source.release.images.web.reference : "ghcr.io/example/shop:1.4.0")'
        port: 8080
```

The source keys images, charts and commits by the name of the Warehouse subscription that found them. Its limits:

- It only reads. Kargo learns nothing of the deployment from it, so Stage health and verification see nothing of the
  component; verify with analysis templates instead.
- It reads Stages in the Application's own namespace, so the Application lives in the Project's namespace.
- Kargo promotes only into a Stage with steps, so give the Stage ones that change nothing, such as `steps` with
  one `compose-output` step.
- KubeVela refuses an Application whose required property may be absent, and a subscription's key is until the Stage
  has Freight, so guard it with `has()` and a fallback, as above.
- `autoUpdate: true` on the source has KubeVela re-dispatch the component when the Freight changes, without a new
  workflow run; it caches for a minute, so a new version reaches the component within a minute or so of its
  promotion. Without it, and without KubeVela's `EnableSourceAutoUpdate` feature gate, the source resolves once per
  workflow run, and a promotion waits for the next one.

## Waiting for Freight in a workflow

The `kargo/v1alpha1/wait-for-freight` step holds an Application's workflow until a Stage has the newest Freight its
Warehouse made, or the Freight `freight` names, by id or alias, and by default until the Stage has verified it. Kargo
does the promoting; the step only reads.

```yaml
workflow:
  steps:
    - name: wait-for-staging
      type: kargo/v1alpha1/wait-for-freight
      properties:
        stage: staging
    - name: deploy
      type: deploy
      properties:
        policies: []
```
