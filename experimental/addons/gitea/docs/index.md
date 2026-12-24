---
title: Gitea
---

The gitea addon installs [Gitea](https://about.gitea.com), a self-hosted Git service: repositories, organisations,
webhooks and an API, in one small pod. Use it where Git has to stay on your own clusters, or as the Git server a
platform's GitOps tools read from and push to (Flux, Argo CD, Kargo) without any credential leaving the cluster.

Gitea runs as one pod with SQLite on its own volume, or against a database you run. That suits demos, CI and small
teams; it is not a highly available Git service (see [Running more than one pod](#running-more-than-one-pod)).

The addon also ships workflow steps that make a repository, a webhook and a deploy key through Gitea's API, each of
which checks before it writes, so running it again changes nothing. They are the `v1alpha1` API line of the `gitea`
crate, so an Application names each one in full, as `gitea/v1alpha1/repository`; the installed definition is
`gitea-v1alpha1-repository`. See [Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a
crate's definitions are named. Each has its own reference page, linked from the [addon's overview](/addons/catalog/gitea/).

## Install

The addon is in the catalog's experimental registry. Gitea's admin account comes from the Secret `adminSecret` names,
`gitea-admin` by default, in `vela-system`, so its password never passes through an Application. Make it before you
enable the addon, by hand or with whatever already writes your Secrets (GitOps, Sealed Secrets, External Secrets), and
Gitea starts with your password:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
kubectl create secret generic gitea-admin -n vela-system \
  --from-literal=username=gitea_admin --from-literal=password="$(openssl rand -base64 24)"
vela addon enable gitea
```

It needs the keys `username` and `password`. Once the addon is enabled, its `gitea-admin` Config template is another way
to make the same Secret: VelaUX's Configs page, where the form's Generate button makes the password in the browser, or
`vela config create gitea-admin --template gitea-admin username=gitea_admin password=...`.

Skip the Secret and the addon makes one for you: the admin `gitea_admin` with a random password, in the `gitea`
namespace. Read it back with:

```shell
kubectl -n gitea get secret gitea-admin -o jsonpath='{.data.password}' | base64 -d
```

Gitea reads the Secret from the `gitea` namespace, so a Job the addon runs copies it there: the Job reads that one
Secret and writes it straight to `gitea`, so the password never passes through KubeVela. A Secret of that name you made
in `gitea` yourself is used as it is and never overwritten. On `clusters` other than the hub, the Secret has to be in
each cluster's `vela-system` too, or each cluster generates its own.

What the copy Job, `gitea-admin-copy`, may do:

- **Read one Secret.** In `vela-system` it may read only the Secret `adminSecret` names, nothing else there.
- **Write Secrets in `gitea`.** Kubernetes RBAC can't limit `create` to one name, so its account may create any Secret
  in the `gitea` namespace; updating is limited to the admin Secret's name. Its Role and binding come with the chart and
  go with it.
- **Check the keys.** A Secret in `vela-system` without `username` or `password` isn't copied: the Job's log names the
  missing key, and it checks again every 10 seconds until you add it.
- **Generate when there's nothing to copy.** With no Secret in either namespace, it writes the generated admin into
  `gitea`. To set your own later, make the Secret in `vela-system` and run
  `vela workflow restart addon-gitea -n vela-system`: the Job runs again and copies yours over the generated one.
- **Run briefly.** It runs when the addon is enabled and again whenever `adminSecret` changes, and exits as soon as the
  Secret is in place.
- **Step aside for your own Secret.** A Secret of that name you make in `gitea` yourself works without the copy: the
  Job sees it wasn't copied, leaves it alone and exits.

This installs Gitea `1.27.3` from the project's chart `12.7.0` at `https://dl.gitea.com/charts`, into the `gitea`
namespace, on the hub alone, or on the clusters `clusters` names. Check it is running:

```shell
vela status addon-gitea -n vela-system
```

The addon needs KubeVela 1.12 or later.

### Signing in

By default Gitea is reachable only inside the cluster, at `http://gitea-http.gitea.svc.cluster.local:3000`. From a
laptop, forward a port and sign in at `http://localhost:3000` with the admin Secret's username and password:

```shell
kubectl -n gitea port-forward svc/gitea-http 3000:3000
```

Registration is closed, so only the admin makes accounts. `registration=true` opens it to anyone who can reach Gitea.

### The admin password

`adminPasswordMode` says how the admin password follows the Secret. With the default, `keepUpdated`, Gitea sets it
from the Secret every time it starts, so a password changed in Gitea's own settings comes back at the next restart.
`initialOnlyNoReset` sets it once, when the account is made, and `initialOnlyRequireReset` also has the admin change it
at the first sign-in.

To change the password, make a new Secret and point `adminSecret` at it; with `keepUpdated` the new password applies
when Gitea restarts, which the parameter change does. Then delete the old one:

```shell
kubectl create secret generic gitea-admin-2 -n vela-system \
  --from-literal=username=gitea_admin --from-literal=password="$(openssl rand -base64 24)"
vela addon upgrade gitea adminSecret=gitea-admin-2
kubectl delete secret gitea-admin -n vela-system
```

A new `username` makes a second admin account beside the first, which stays until you remove it in Gitea.

### Credentials from a secret store

With `secretSource=external-secrets`, the admin's username and password come from a store you already run (Vault, AWS
Secrets Manager, and the rest External Secrets reads) instead of a Secret in `vela-system`. The addon then makes an ExternalSecret that
keeps the Secret `adminSecret` names in `gitea`, and runs no copy Job. It needs the
[external-secrets](/addons/catalog/external-secrets) addon 1.0.0 or later, which `vela addon enable` installs first,
and a store on every cluster Gitea goes to. `adminCredentials.key` is where the credentials sit in the store, with
`username` and `password` as its properties unless `usernameProperty` and `passwordProperty` say otherwise:

```shell
vela addon enable gitea secretSource=external-secrets secretStore.name=platform \
  adminCredentials.key=gitea/admin
```

`secretStore.kind` is `ClusterSecretStore` by default; a `SecretStore` has to be in `gitea`. External Secrets reads
the store again every `secretStore.refreshInterval`, an hour by default, so a password rotated in the store reaches the
Secret within that, and Gitea at its next restart with `keepUpdated`.

With an external database, `externalDatabase.passwordRemoteRef` has External Secrets keep the database password's
Secret too, under the name and key `passwordSecret` gives:

```shell
vela addon enable gitea secretSource=external-secrets secretStore.name=platform \
  adminCredentials.key=gitea/admin database=external externalDatabase.host=postgres.db.svc:5432 \
  externalDatabase.user=gitea externalDatabase.passwordSecret.name=gitea-db \
  externalDatabase.passwordRemoteRef.key=gitea/database externalDatabase.passwordRemoteRef.property=password
```

Without it, Gitea reads that Secret as you made it. The ExternalSecrets go in with the chart, into the namespace it
makes, so they work the same with Flux and Argo CD, and go with the chart on disable, their Secrets with them.

Switching `secretSource` on a running addon either way changes the Secret in place: External Secrets takes over the
copy, or the copy Job writes it again from the Secret in `vela-system`. Gitea keeps the password it has until it restarts:

```shell
kubectl -n gitea rollout restart deploy/gitea
```

Already running gitea, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already running
gitea?](/addons/catalog/gitea/already-running) has what the addon does with it, what it refuses, and how to hand it
over.

## Reaching Gitea

`expose` says how Gitea is reached, and the addon sets Gitea's `ROOT_URL` to match, since every clone URL and link
Gitea shows is built from it:

| `expose` | Gitea is reached | `ROOT_URL` |
| --- | --- | --- |
| `port-forward` (the default) | inside the cluster, and from a laptop through `kubectl port-forward` | `http://gitea-http.gitea.svc.cluster.local:3000/` |
| `node-port` | on a port of every node, `nodePort` or one the cluster picks | `http://<host>:<nodePort>/` with both set, else the in-cluster URL |
| `load-balancer` | through a load balancer on port 3000 | `http://<host>:3000/` with `host` set, else the in-cluster URL |
| `ingress` | through an Ingress for `host`, with TLS from `ingress.tlsSecret` | `https://<host>/` with TLS, else `http://<host>/` |
| `gateway` | through a Gateway API HTTPRoute for `host`, attached to `gateway.parentRefs` | `https://<host>/` with `gateway.tls`, else `http://<host>/` |

`ingress` and `gateway` need `host`. Where none of these is right, such as a port-forward from a laptop when you want
clone URLs you can paste, set `rootURL` yourself (`rootURL=http://localhost:3000/`). Releases under another
`releaseName` move the Service, and the in-cluster URL with it, to `<release>-gitea-http`, or `<release>-http` when the
release name holds `gitea`.

### SSH

Gitea's SSH server is off, since Flux, Argo CD and Kargo all read and write over https. Setting `ssh` turns it on
(`ssh.enabled=true` is enough), with its own Service, `gitea-ssh`, whose type is `ssh.serviceType` (`ClusterIP` by default, so in-cluster only). Deploy
keys are for SSH, so the `deploy-key` step needs it.

## Data

Gitea keeps repositories, attachments and, with SQLite, its database on a 10Gi PersistentVolumeClaim,
`gitea-shared-storage`, that the chart makes. `persistence.size` and `persistence.storageClass` set the claim, and
`persistence.existingClaim` names one of yours instead. With `persistence.enabled=false` the data is in an emptyDir
and goes with the pod.

Gitea runs as one pod with the `Recreate` strategy: the volume is ReadWriteOnce and holds SQLite and Gitea's queue, which
two pods can't share, so an upgrade or a parameter change stops the old pod before the new one starts, and Gitea is
down for that moment.

### An external database

`database=external` points Gitea at a PostgreSQL, MySQL or SQL Server database you run. Its password comes from a
Secret of yours in the `gitea` namespace, which Gitea reads into its environment, so it never passes through the
addon:

```shell
kubectl -n gitea create secret generic gitea-db --from-literal=password='<the password>'
vela addon enable gitea database=external externalDatabase.host=postgres.db.svc:5432 \
  externalDatabase.user=gitea externalDatabase.passwordSecret.name=gitea-db
```

The repositories stay on Gitea's volume either way. The chart's own PostgreSQL and Valkey subcharts are all off: they
run Bitnami's frozen, unpatched images.

### Backups

`gitea dump` writes the database, the repositories and the configuration to one zip, which you then copy out:

```shell
kubectl -n gitea exec deploy/gitea -c gitea -- gitea dump --file /tmp/gitea-dump.zip
kubectl -n gitea cp -c gitea "$(kubectl -n gitea get pod -l app.kubernetes.io/name=gitea -o name | cut -d/ -f2)":/tmp/gitea-dump.zip ./gitea-dump.zip
```

A snapshot of the PersistentVolumeClaim, where the storage class supports one, does as well.

### What disabling leaves

With `keepData` on, the default, disabling the addon leaves the `gitea-shared-storage` claim, and every repository on
it, whichever installer installed Gitea: KubeVela's installer is told never to delete it, Flux uninstalls through Helm,
which honours the claim's `helm.sh/resource-policy: keep`, and Argo CD honours its `Delete=false`. Enabling the addon
again, with any installer, picks the claim up, repositories and all. The `gitea` namespace stays too. The copy of the
admin Secret in it, the generated one, or the Secrets External Secrets kept, go with the chart, but one you made there
yourself stays. The admin Secret in `vela-system` stays too, and so do any `gitea-admin` and `gitea-access` Configs,
though a Config's status reads `Error` while the addon is disabled, since its template goes with it; it clears when the
addon is enabled again. To clear them out:

```shell
kubectl -n gitea delete pvc gitea-shared-storage
kubectl delete secret gitea-admin -n vela-system
kubectl delete namespace gitea
```

With `keepData=false`, disabling deletes the claim, and the volume with it where its storage class deletes volumes
with their claims.

## Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused.

```shell
vela addon enable gitea installWith=flux
```

With either, the addon reports healthy once the HelmRelease or Argo CD Application is applied, before Gitea itself is
up; `kubectl -n gitea get pods` shows when it is.

## Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/gitea/parameters) page. For a chart
setting with no parameter, the hidden `values` parameter passes chart values as they are, as in Gitea's
[chart values for 12.7.0](https://gitea.com/gitea/helm-gitea/src/tag/v12.7.0/values.yaml), and any Gitea setting goes
under `values.gitea.config.<section>`. They override what the parameters set. Nothing checks them, so use it at your
own risk, with one exception: a password, token or key in `values` (the admin password, the database and mailer
passwords, Gitea's own secret key, internal token and JWT secret, the metrics token, the signing key, and LDAP and
OAuth secrets) is refused, naming where it belongs instead. KubeVela records the values it installs, Secret data
included, so a secret there would be kept in plain text. Gitea's own secret key, internal token and JWT secret are made
by Gitea on its first start and kept on its volume.

`pushToCreate` lets a `git push` to a repository that doesn't exist make it, under a user or organisation that does,
which suits demos and CI. Gitea makes a pushed repository private. `monitoring` turns on Gitea's metrics and a ServiceMonitor, which needs the Prometheus operator's
CRDs, or the install fails. `giteaVersion` sets Gitea's own version: `1.27.3` by default, the last 1.27 release, three
security releases past the `1.27.0` the chart ships with. Gitea upgrades its database when it starts and refuses one a
newer Gitea wrote, so never lower it.

`version` is the chart's version: exact, or a range within major 12 at `12.7.0` or later, such as `^12.7.0`. Chart 13
is refused: it rewrites the values the addon sets, and a later version of the addon will map it, with Gitea 28.

### Running more than one pod

The addon has no `replicas`. More than one Gitea pod needs storage many pods can write to (ReadWriteMany), an external
database, and a shared cache, session store and queue, which the chart's
[high availability guide](https://gitea.com/gitea/helm-gitea/src/tag/v12.7.0/docs/ha-setup.md) covers. With
`database=external`, the rest goes through `values` (`replicaCount`, `persistence.accessModes`, `strategy`, and the
`gitea.config` `cache`, `session` and `queue` sections).

## Workflow steps

The steps call Gitea's API with a token. Make one for the admin, or for a user of its own, in Gitea's settings, or from
the pod:

```shell
kubectl -n gitea exec deploy/gitea -c gitea -- gitea admin user generate-access-token \
  --username gitea_admin --token-name kubevela --scopes write:repository,write:organization --raw
```

`write:repository` makes repositories, webhooks and deploy keys, `write:organization` makes organisations, and
`write:admin` is needed only to make a repository for another user. Then put it in a Config of the `gitea-access`
template, in the namespace of the Applications that use it:

```shell
vela config create gitea --template gitea-access --namespace kargo-demo \
  username=gitea_admin token=<the token>
```

Its `url` defaults to the in-cluster URL, `http://gitea-http.gitea.svc.cluster.local:3000`, which is where KubeVela's
controller reaches Gitea; point it at any other Gitea, or a Forgejo, the same way. A step names the Config in `access`,
and sends the token to Gitea from the Config's Secret, so the token is never in the step, its outputs or the
Application's status. The Config is not sensitive, so the steps can read its URL; anyone who can read Secrets in that
namespace can read the token, so give it the narrowest scopes that do the job.

| Step | Does |
| --- | --- |
| `gitea/v1alpha1/repository` | makes a repository, and its organisation, when missing, optionally as a one-off copy of a public repository; outputs its clone URL |
| `gitea/v1alpha1/webhook` | adds a webhook, identified by its URL, when missing |
| `gitea/v1alpha1/deploy-key` | adds a deploy key, identified by its title, when missing |

None of them changes or deletes anything that exists: a webhook or deploy key that is there but differs fails the step,
naming what differs, for you to change in Gitea. Each page has an example.

### Webhooks to receivers in the cluster

Gitea sends webhooks only to public addresses by default. A receiver in the cluster (a Flux Receiver, Argo CD, Kargo)
has a private one, so allow private addresses first, or every delivery fails:

```shell
vela addon upgrade gitea 'webhookAllowedHosts={private}'
```

`webhookAllowedHosts` takes Gitea's `ALLOWED_HOST_LIST` names (`private`, `external`, `loopback`, `*`) and host or
CIDR patterns. Gitea 28 changes this setting, which a later version of the addon will follow.

## Gitea versions

Gitea moved from 1.27 to 28.0 in September 2026, and 1.27 gets no more releases. This version of the addon stays on
1.27 because chart 12.7.0 does; Gitea 28 and chart 13 come with the next major version of the addon. Until then, keep
`giteaVersion` at the newest 1.27 and treat the addon as for demos, CI and small teams.
