---
title: External Secrets
---

The external-secrets addon installs the [External Secrets Operator](https://external-secrets.io) (ESO), a CNCF project
that keeps Kubernetes Secrets in step with a secret store outside the cluster: AWS Secrets Manager, Azure Key Vault,
Google Secret Manager, HashiCorp Vault, OpenBao, 1Password and some forty more. The secret lives in the store, where
it's rotated and audited, and an ExternalSecret in the cluster says which values to copy into which Secret.

With the addon, an Application declares its secrets the same way it declares the rest of itself: a `store` component
says where they come from, an `external-secret` component (or the `secret-env` trait on a workload) says what to read,
and the workload reads an ordinary Secret. No credential is ever written into the Application.

The addon's definitions are the `v1alpha1` API line of the `external-secrets` crate, so an Application names each one
in full, as `external-secrets/v1alpha1/store`; the installed definition is `external-secrets-v1alpha1-store`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/external-secrets/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable external-secrets
```

This installs ESO `2.15.0` from its chart at `https://charts.external-secrets.io` into `external-secrets`, on every
cluster, or the ones `clusters` names: Secrets are per cluster, so the stores that fill them are too. Check it's
running:

```shell
vela status addon-external-secrets -n vela-system
kubectl -n external-secrets get pods
```

Three Deployments come up: the controller, which syncs secrets; the webhook, which checks stores and ExternalSecrets as
they're written; and the cert-controller, which issues the webhook's certificate.

The addon needs KubeVela 1.12 or later, and ESO's chart needs Kubernetes 1.34 or later, so the addon is refused on an
older cluster unless `chartInstall=false`, which installs the definitions alone, beside an ESO you run another way.

`version` is ESO's version, exact, at `2.7.0` or later within 2. ESO supports only its newest minor, and asks that you
upgrade one minor at a time, reading each release's notes on the way: the addon doesn't stop a bigger jump, so take it
in steps. ESO's [stability and support](https://external-secrets.io/latest/introduction/stability-support/) page lists
the Kubernetes versions each minor is tested on.

### CRDs

ESO has 25 CRDs: six in `external-secrets.io` (SecretStore, ClusterSecretStore, ExternalSecret, ClusterExternalSecret,
PushSecret, ClusterPushSecret) and nineteen generators in `generators.external-secrets.io`. Together they're about
2 MiB, too big to carry in every Helm release revision, so a Job of the addon's applies them server-side from the
release's `deploy/crds/bundle.yaml`, on each cluster, before the chart, and every installer then installs the chart
without CRDs of its own. So the CRDs upgrade with the addon, which Helm never does by itself: a new `version` is a new
Job, which applies that release's CRDs before the chart moves on. While the Job fails, the addon shows it as not healthy
and retries; its log says why:

```shell
kubectl -n vela-system get jobs | grep external-secrets-crds
kubectl -n vela-system logs job/<that job>
```

The Job downloads the bundle from `raw.githubusercontent.com`, so each cluster needs to reach it. Where it can't, put a
mirror behind `crdsURL`, laid out as `<crdsURL>/v<version>/deploy/crds/bundle.yaml`. The Job runs `alpine/k8s`
(kubectl and curl), pinned by digest, as a non-root user with a ServiceAccount that may only read and write
CustomResourceDefinitions.

An ESO you installed by hand already owns its CRDs through Helm, and the Job's apply would fight it for them. Uninstall
it first, keeping its CRDs, or leave it be and enable the addon with `chartInstall=false` for the definitions alone.

### Installers

`installWith` picks what installs the chart: `vela` (the default), `flux` (a Flux HelmRelease; needs the fluxcd addon
4.0.0 or later) or `argo` (an Argo CD Application; needs the argocd addon 1.0.0 or later). The CRDs Job runs the same
way under each.

```shell
vela addon enable external-secrets installWith=flux
```

### Webhook certificates

The webhook needs a serving certificate the API server trusts. By default ESO's own cert-controller makes one, and a
CA for it, and keeps the webhook's configuration pointing at that CA. Nothing else is needed.

Where certificates come from cert-manager by policy, `certificates=cert-manager` has a cert-manager Certificate issue it
instead, from the issuer named, and leaves the cert-controller out. The issuer is a ClusterIssuer by default, or an
Issuer in `external-secrets`. This needs the [cert-manager addon](/addons/catalog/cert-manager/) 3.0.0 or later, which
the addon then installs first.

```shell
vela addon enable external-secrets certificates=cert-manager issuer.name=platform-ca
```

### Signing in to a cloud with the controller's identity

On a cluster with a workload identity, a store can sign in as ESO's controller rather than with a key of its own.
`podIdentity` sets that up on the controller's ServiceAccount: `aws.roleArn` for IAM Roles for Service Accounts,
`azureWorkload.clientId` for Azure Workload Identity, or `gcp.serviceAccount` for GKE Workload Identity. One at a time;
stores on that cloud then need no `credentials`.

```shell
vela addon enable external-secrets podIdentity.aws.roleArn=arn:aws:iam::111122223333:role/external-secrets
```

The role is shared by every store that leaves out its own sign-in, in every namespace, so give it only what those
stores should read. A store's own `auth` (a ServiceAccount of the namespace's, say) narrows that per team.

### Running more than one

`replicas` runs that many of each of the three, and with more than one the controller elects a leader, so only one
syncs at a time. `highAvailability` then adds a PodDisruptionBudget to each, so a node drain always leaves one
running. `monitoring` adds ServiceMonitors, for a cluster with the Prometheus operator. The full list of what the addon
takes is on the [parameters page](/addons/catalog/external-secrets/parameters).

### Chart values

`values` passes anything else to the chart as written, and wins over what the addon's own parameters set. The chart's
[values reference](https://github.com/external-secrets/external-secrets/blob/v2.15.0/deploy/charts/external-secrets/values.yaml)
lists every key for the version the addon installs by default. `installCRDs` stays `false` whatever `values` says
there: the Job owns the CRDs.

Already running external-secrets, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already
running external-secrets?](/addons/catalog/external-secrets/already-running) has what the addon does with it, what it
refuses, and how to hand it over.

## Stores

A store says where secrets come from and how ESO signs in there. `scope: namespace` makes a SecretStore, which only
ExternalSecrets in its own namespace can use; `scope: cluster` makes a ClusterSecretStore, which every namespace can, so
platform teams usually own the cluster stores and narrow them with `allowedNamespaces`.

A ClusterSecretStore with no `allowedNamespaces` lets every namespace read everything it can reach. With the
`kubernetes` provider that means any namespace reading the Secrets of the one the store points at, so give each cluster
store the namespaces that should use it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: platform-secrets
  namespace: vela-system
spec:
  components:
    - name: aws
      type: external-secrets/v1alpha1/store
      properties:
        scope: cluster
        provider:
          aws:
            service: SecretsManager
            region: eu-west-1
        credentials:
          name: aws-eso
          type: aws-access-key
        allowedNamespaces:
          selector:
            team: shop
```

`provider` takes one backend, under its name as in ESO's `spec.provider`, with its settings. VelaUX offers the common
ones first, `aws`, `azurekv`, `gcpsm`, `vault`, `openBao`, `kubernetes` and `onepasswordSDK`, and every other provider
ESO supports under More; the [store's page](/addons/catalog/external-secrets/definitions/external-secrets-v1alpha1-store) lists them all
with their settings.

The store's status says whether ESO reached the provider with what it was given, and if not, why:

```shell
vela status platform-secrets -n vela-system
```

### Credentials

Where a provider signs in with a key or a token rather than a workload identity, keep it in a Config made from the
addon's `external-secrets-credentials` template, and name that Config in the store's `credentials` with its type. Each
type holds the keys its provider reads:

| Type | For | Keys |
| --- | --- | --- |
| `aws-access-key` | `aws` | `access-key-id`, `secret-access-key` |
| `azure-service-principal` | `azurekv` | `client-id`, `client-secret` |
| `gcp-service-account-key` | `gcpsm` | `secret-access-credentials` |
| `vault-token`, `vault-approle`, `vault-userpass` | `vault`, `openBao` | `token`; `secret-id`; `password` |
| `kubernetes-token` | `kubernetes` | `token` |
| `onepassword-service-account` | `onepasswordSDK` | `token` |
| `basic` | any other provider | `username`, `password` |

```shell
vela config create aws-eso -t external-secrets-credentials -n vela-system \
  type=aws-access-key access-key-id=AKIA... secret-access-key=...
```

The Config is a Secret, so make it in the store's namespace, or for a cluster store in the namespace
`credentials.namespace` names (the Application's by default). Where a provider's sign-in has no type here, its own `secretRef` fields name any
Secret you keep yourself, by key. The store refuses a credential typed in as a value, which would land in the
Application and in KubeVela's record of what it applied.

## Reading secrets

An `external-secret` component makes a Secret from the store and keeps it in step:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-db
      type: external-secrets/v1alpha1/external-secret
      properties:
        store:
          name: shop-secrets
        refreshInterval: 15m
        data:
          - key: password
            remoteKey: shop/db
            property: password
```

It reads the store again every `refreshInterval` (an hour by default), or with `refresh: OnChange` only when its
properties change. The Secret belongs to the ExternalSecret, so removing the component deletes the Secret too, and a
pod still using it fails at its next start; `creationPolicy: Orphan` leaves it behind instead.

For one workload, the `secret-env` trait does the same beside it and points its containers at the Secret, as
environment variables or, with `mount: volume`, as files:

```yaml
      traits:
        - type: external-secrets/v1alpha1/secret-env
          properties:
            store:
              name: shop-secrets
            data:
              - key: DB_PASSWORD
                remoteKey: shop/db
                property: password
```

An environment variable doesn't change in a running pod, so a rotated secret reaches it at the next rollout; a mounted
file follows within a minute or so.

`template` on an `external-secret` shapes the Secret from what it read, with ESO's Go templates, such as a connection
string built from a username and password. Write only the template there: a literal value in it is written into the
Application like any other property.

### Rotating a secret

After rotating a secret in the store, the `sync-secret` workflow step has ESO read it now rather than at the next
refresh, and waits until it has, so the steps after it see the new value:

```yaml
  workflow:
    steps:
      - name: secrets
        type: apply-component
        properties:
          component: shop-db
      - name: sync
        type: external-secrets/v1alpha1/sync-secret
        properties:
          name: shop-db
      - name: shop
        type: apply-component
        properties:
          component: shop
```

Without `name`, it syncs every ExternalSecret the Application made. It syncs only the Application's own: KubeVela
refuses a step's change to an object another Application deployed.

### Generated passwords

The `password` component has ESO generate a random password into a Secret, for a credential nothing outside the
cluster needs to know, such as the one a database and its service share. It's made once and kept: the Secret is
immutable, and ESO never generates it again while it exists. `rotateEvery` makes a new one at that interval instead.

Deleting the component deletes the password with it, and a new component makes a new one, so a database whose data
outlives the Application should set `keep`, which leaves the Secret behind. To keep a copy in a store too, push it with
a `push-secret` component.

## Credentials for other addons

Addons whose charts read a credential from a Secret can take it from a store instead of having it typed into the
addon, with their `secretSource` parameter set to `external-secrets` and `secretStore` naming a ClusterSecretStore.
The addon then has an ExternalSecret keep that Secret, and installs this addon first. Each addon's guide says which of
its credentials this covers and where in the store each is read from.

## Disabling

Delete the Applications that use the addon's definitions first: KubeVela refuses to disable it while any does, naming
them.

```shell
vela addon disable external-secrets
```

Disabling removes ESO's Deployments, its webhook with its configuration, and their RBAC, and leaves its CRDs, so
stores, ExternalSecrets and Secrets made some other way stay, as do the Secrets of ExternalSecrets with
`creationPolicy: Orphan`. Nothing keeps those in step until ESO is back, and with its webhook gone they can be deleted
as any object can.

While ESO runs, its webhook checks every write and delete of a store or ExternalSecret, and with
`webhookFailurePolicy: Fail` (the default) the API server refuses them while the webhook can't answer, such as when
its pod is down. `webhookFailurePolicy=Ignore` lets them through unchecked instead.
