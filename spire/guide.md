---
title: Guide
sidebar_position: 20
displayed_sidebar: addons
---

<!-- The addon's README at release/spire/0.1.0. -->

## Why SPIRE

Services prove who they are to each other with secrets: API keys, passwords, long-lived certificates. Someone has
to create each one, deliver it, rotate it, and find every copy when it leaks.

[SPIFFE](https://spiffe.io) replaces those with an identity the platform issues. Each workload gets a name, a URI
such as `spiffe://prod.acme.io/ns/shop/app/payments/component/ledger`, in a short-lived X.509 certificate or JWT
called an SVID. [SPIRE](https://github.com/spiffe/spire) is the implementation: an agent on every node works out
which pod is asking, by what Kubernetes says about it rather than by anything the pod presents, and hands it the
SVIDs it is entitled to. They last hours and are renewed automatically, so there is nothing to distribute and
little to steal.

Where it helps:

- **Service-to-service authentication.** Two services verify each other with mutual TLS, with no shared secret
  and no certificates to manage.
- **Getting rid of static cloud and Vault credentials.** A workload presents a JWT-SVID to AWS, GCP, Azure or
  Vault, which verify it through OIDC and hand back short-lived credentials.
- **Identity across clusters and organisations.** Federation lets workloads in separate trust domains verify
  each other without sharing a certificate authority.
- **Authorisation by identity.** A stable, verifiable name for each workload is something policy can be written
  against, where IP addresses and network location are not.

This addon installs SPIRE and adds KubeVela definitions so that an application asks for an identity with a trait,
without anyone writing SPIRE resources by hand.

## What you get

| | |
| --- | --- |
| SPIRE | server, agent, SPIFFE CSI driver and controller manager, on each cluster |
| `spiffe-helper` trait | the certificate, key and trust bundle as files, kept renewed, for software that knows nothing about SPIFFE |
| `spiffe-workload-api` trait | the Workload API socket, for software that speaks SPIFFE itself |
| `spiffe-id` trait | an identity of the component's own, in the format the platform set, with its own lifetimes and federation |
| Federation | trust in other trust domains, set when the addon is enabled |
| Optional | the OIDC discovery provider; Tornjak, a web UI, behind your identity provider |

## Prerequisites

- **KubeVela 1.11 or later.**
- **One namespace that allows privileged pods**, for the two parts that run on every node. No SPIRE install
  can do without it, and the addon keeps it to those two. See
  [Namespaces and host access](#namespaces-and-host-access).
- **A default StorageClass.** The server keeps its data on a 1Gi volume. Set another class through `values`
  (`values.global.spire.persistence.storageClass`).
- **Access to the images**, or a mirror of them: the SPIRE images on `ghcr.io`, and, for the features that use
  them, `ghcr.io/spiffe/spiffe-helper` and `quay.io/oauth2-proxy/oauth2-proxy`. See
  [Using a private registry](#using-a-private-registry).
- **A trust domain name.** It is the host part of every SPIFFE ID and is awkward to change later. A DNS name you
  control is the usual choice; it does not have to resolve.
- **Kubernetes 1.22 or later.**

Only for some features:

- Tornjak: a network plugin that enforces NetworkPolicies, port ranges included. Behind a sign-in, also an
  ingress controller and an OIDC application at your identity provider.
- Federation: a bundle endpoint the other side can reach, and theirs reachable from your SPIRE server.
- `labels`, `annotations` and `postRender`: KubeVela 1.12.0 or later. See
  [Labels, annotations and patches](#labels-annotations-and-patches).

## Install

The addon is in the experimental registry. Add it once:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental
```

Then enable the addon:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io clusterName=prod-eu
```

**The addon reports healthy once the cluster has accepted SPIRE's resources, not once SPIRE runs.** A server
that cannot start, an image that cannot be pulled or a volume that cannot be provisioned does not show in
`vela addon status`, so look at the pods as well. `waitForReady=true` makes Helm wait until they are ready,
for up to five minutes an attempt, and the addon is then not healthy until SPIRE is. It is off by default
because of what it costs: KubeVela keeps retrying an install that cannot become ready, one wait after
another, and a corrected upgrade or a disable takes effect only after the tries ahead of it.

Check it:

```shell
vela addon status spire
kubectl -n spire-server get pods     # spire-server-0
kubectl -n spire-system get pods     # a spire-agent and a spiffe-csi-driver pod per node
```

| Parameter | Default | |
| --- | --- | --- |
| `trustDomain` | `example.org` | The host part of every SPIFFE ID. Set your own before enabling: it cannot be changed by an upgrade. See [Operating it](#operating-it). |
| `clusterName` | `example-cluster` | Name of this cluster as SPIRE knows it. |
| `namespace` | `spire-system` | Namespace of the agent and the CSI driver. It has to allow privileged pods. |
| `serverNamespace` | `spire-server` | Namespace of everything else: the server, the controller manager, the OIDC discovery provider, Tornjak. |
| `createNamespace` | `true` | Create both namespaces. Turn it off when they are provisioned another way. |
| `waitForReady` | `false` | Report the addon healthy only once SPIRE's pods are ready. See the note above. |
| `restartOnUpgrade` | on with one server replica, off with more or with `waitForReady` | Restart SPIRE's pods at each upgrade of the chart. See [Operating it](#operating-it). |
| `chartRepository` | `https://spiffe.github.io/helm-charts-hardened/` | Chart repository, or OCI registry path, the two charts come from. See [Using a private registry](#using-a-private-registry). |
| `chartRepositorySecret` | | Secret in `vela-system` with a login for it. |
| `clusters` | all | Clusters to install on. See [More than one cluster](#more-than-one-cluster). |
| `defaultIdentity` | `true` | Give pods without an identity of their own `spiffe://<trustDomain>/ns/<namespace>/sa/<serviceAccount>`. |
| `identityTemplate` | | One format of your own for every ID on the cluster. See [Who decides the identity](#who-decides-the-identity). |
| `federation` | none | Trust domains to federate with. See [Trusting another trust domain](#trusting-another-trust-domain). |
| `oidcDiscoveryProvider` | `false` | Install the OIDC discovery provider. |
| `jwtIssuer` | `https://oidc-discovery.<trustDomain>` | Issuer URL in JWT-SVIDs. |
| `tornjak.enabled`, `tornjak.auth` | off | Tornjak, and its sign-in. See [Tornjak](#a-web-ui-tornjak). |
| `values` | | Extra values for the [spire chart](https://github.com/spiffe/helm-charts-hardened/tree/main/charts/spire). |
| `valuesFrom` | | Chart values read from Secrets or ConfigMaps, for what must not be written here. See [Secrets](#secrets). |
| `labels`, `annotations` | | Put on every object the addon installs, pod templates included. See [Labels, annotations and patches](#labels-annotations-and-patches). |
| `postRender.spire`, `postRender.crds` | | Patches for what each chart renders. Same section. |

`values` is merged with what the other parameters produce. A value there replaces one from a parameter left at
its default, and enabling fails if it contradicts a parameter you set:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io values.spire-server.podLabels.team=identity
```

A few things `values` cannot do, because the addon owns them and its protections depend on them: install
Tornjak (`tornjak.enabled`), change the default identity's format (`identityTemplate`), change the controller
manager's class, move SPIRE or one of its parts out of its namespaces (the chart's `namespaceOverride`
settings included) or turn the chart's two-namespace layout off, and, with Tornjak installed, rename the
server (`spire-server.nameOverride`). Enabling fails if it tries. A Secret named in `valuesFrom` cannot do
them either. The addon cannot read it, so nothing is refused, but the addon writes each of these settings
itself and what it writes overrides what a Secret gives: the setting in the Secret is ignored. Everything else
in a Secret is applied unchecked, so it belongs to those who may enable the addon and nobody else.

### What is refused when enabling

A parameter that cannot be right, or a combination that cannot work, fails `vela addon enable` before anything
is installed. The checks on combinations are together in `resources/validation.cue`, and every one of them
that fails is listed in the one error, with its reason. A single parameter that does not fit its pattern is
reported on its own, by the parameter's name and without a reason, and so is a value in `values` that
contradicts something the addon owns. What is refused:

- `trustDomain` that is not a name SPIFFE accepts: lowercase letters, digits, dots, hyphens and underscores.
- A namespace Kubernetes or KubeVela owns (`default`, `kube-system`, `kube-public`, `kube-node-lease`,
  `vela-system`), since the addon sets the Pod Security level of the namespaces it is given.
- `tornjak.auth` without `tornjak.enabled`, `tornjak.apiServerURL` together with `tornjak.auth`, and a sign-in
  where neither `emailDomains` nor `allowedGroups` names anyone.
- A federation entry with `https_spiffe` and no `endpointSPIFFEID`, with `https_web` and one, with this
  cluster's own trust domain, or with a trust domain another entry already has.
- More than one server replica on the server's embedded database: give `values.spire-server.dataStore.sql.databaseType`
  with `values.spire-server.replicaCount`, in `values` and not only in a Secret, which the addon cannot read.
- An `identityTemplate` that is not a SPIFFE ID or leaves the pod's namespace out.
- `valuesFrom`, or the server's autoscaling, without `restartOnUpgrade` set to `true` or `false`: the addon
  cannot see how many server replicas they give, and restarting several at once stops them all.
- A value in `values` for something a parameter owns, as above.
- A CUE template in `postRender` for a chart together with `labels` or `annotations`, which use a template
  of the addon's own.

The traits do the same for an application: `spiffe-helper` refuses two files with one name, a file mode or a
mount path that is not one, and running as root; `spiffe-id` refuses a property it does not have, a lifetime
that is not a duration, and a trust domain the addon does not federate with.

### Secrets

What you pass as a parameter, `values` included, is stored as it is in the addon's Application on the control
plane, where anyone who may read Applications in `vela-system` can read it. Do not put a secret there. There
are two ways to keep one out:

- **`valuesFrom`** reads chart values from a Secret, or a ConfigMap, in `vela-system`, on the control plane.
  It holds them as YAML under the key `values.yaml`, or under the one `key` names, and `optional: true` lets
  the install go on when it is missing:

  ```yaml
  apiVersion: v1
  kind: Secret
  metadata:
    name: spire-values
    namespace: vela-system
  stringData:
    values.yaml: |
      spire-server:
        dataStore:
          sql:
            password: <the database password>
  ```

  ```shell
  vela addon enable experimental/spire trustDomain=prod.acme.io \
    'valuesFrom[0].kind=Secret' 'valuesFrom[0].name=spire-values' \
    restartOnUpgrade=false \
    values.spire-server.dataStore.sql.databaseType=postgres \
    values.spire-server.dataStore.sql.host=db.acme.io
  ```

  The Application then names the Secret and not the password. `values` overrides what a Secret gives, and so
  do the settings the addon owns: a Secret that turns Tornjak on, moves a part of SPIRE to another namespace
  or changes the default identity's format is not refused, since the addon cannot read it, and has no effect.
  The addon cannot read the Secret, so with `valuesFrom` it asks you to decide `restartOnUpgrade` yourself:
  `false` with several server replicas, `true` with one. A change to the Secret is not applied at once:
  KubeVela notices it when it next reconciles the addon's Application, which its documentation puts at about
  five minutes, and upgrades the chart then. Running `vela addon upgrade` with the same parameters does it
  straight away. This has not been tried here.
- **The chart's own references to Secrets**, where it has them. For the database password that is
  `values.spire-server.dataStore.sql.externalSecret` (`enabled`, `name`, `key`), which points the server at a
  Secret in its own namespace.

### What gets installed

On each cluster, from the [SPIFFE Helm charts](https://github.com/spiffe/helm-charts-hardened):

- `spire-crds` 0.6.1: the `ClusterSPIFFEID`, `ClusterFederatedTrustDomain` and `ClusterStaticEntry` CRDs
- `spire` 0.31.1 (SPIRE 1.16.0): the server with its controller manager in `serverNamespace`, and the agent and
  CSI driver on every node in `namespace`

On the control plane: the three trait definitions.

The charts are installed by KubeVela's built-in `helmchart` component, so the addon depends on no other addon.

### Namespaces and host access

Two parts of SPIRE have to reach into the node they run on. Nothing else does, so the addon puts those two in
a namespace of their own and holds the rest to the strictest Pod Security level.

| Namespace | What runs there | Pod Security level | Access to the node |
| --- | --- | --- | --- |
| `spire-system` (`namespace`) | SPIRE agent, SPIFFE CSI driver | `privileged` | see below |
| `spire-server` (`serverNamespace`) | SPIRE server and its signing keys, controller manager, OIDC discovery provider, Tornjak and its sign-in proxy | `restricted` | none |

Why the two need it:

- **The agent** has to find out which pod is calling it. It reads the caller's process from the node's process
  table (`hostPID`), asks the node's kubelet about it over the node's network (`hostNetwork`), and keeps its
  socket in a directory of the node (`hostPath`) so that the CSI driver can hand it on.
- **The CSI driver** mounts that socket into the pods that ask for it. Kubernetes lets only a privileged
  container make a mount that other pods on the node can see.

This is how SPIRE works on Kubernetes, not a choice of this addon. The alternative to the CSI driver is for
every workload to mount the node's directory itself, which moves the host access from one namespace of yours
into every application namespace.

What it means for you:

- If an admission policy of your cluster (Kyverno, Gatekeeper, a Pod Security exemption list) forbids
  privileged pods, exempt `spire-system`, and only that.
- Let only platform administrators create pods in either namespace. A pod in `spire-system` may ask for the
  node; a pod in `spire-server` sits next to the signing keys.
- The server is no longer in a namespace where a privileged pod can be created, which is the point of the
  split.

To keep everything in one namespace, name the same one twice. It then has to be privileged, and the server
shares it:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io namespace=identity serverNamespace=identity
```

### Into existing namespaces

If something else provisions your namespaces, create both there, make sure the one for `namespace` allows
privileged pods, and tell the addon to leave them alone:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io \
  namespace=identity-nodes serverNamespace=identity createNamespace=false
```

The one for `serverNamespace` can be held to the `restricted` level; what the addon installs there meets it.

### Using a private registry

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io values.global.spire.image.registry=registry.acme.io
```

That covers the SPIRE images. The two other images are parameters where they are used: `image` on the
`spiffe-helper` trait, and `tornjak.auth.image` for the sign-in proxy.

The charts themselves, `spire-crds` and `spire`, are fetched by KubeVela on the control plane from
`chartRepository`. Where the control plane cannot reach `spiffe.github.io`, point it at a mirror that serves
the same two charts in the versions under [What gets installed](#what-gets-installed):

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io \
  chartRepository=https://charts.acme.io/spiffe/ \
  values.global.spire.image.registry=registry.acme.io
```

The mirror can also be an OCI registry: give the path that holds both charts, and each chart is fetched as
`<path>/spire-crds` and `<path>/spire`. A repository that needs a login takes `chartRepositorySecret`, the name
of a Secret in `vela-system` with the credentials: a user name and password or a registry login
(`kubernetes.io/dockerconfigjson`) for an OCI registry, and for an `https` chart repository also a token or a
client certificate. A token does not work with an OCI registry.

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io \
  chartRepository=oci://registry.acme.io/charts \
  chartRepositorySecret=charts-login \
  values.global.spire.image.registry=registry.acme.io
```

Installing from an OCI registry, and with a login, has been checked as far as KubeVela asking the registry
for the right chart, not through to an install.

### Labels, annotations and patches

Some clusters admit a workload only with certain labels on it, and many teams want ownership or cost labels
on everything they run. The chart can label the pods of some of its parts (`values.spire-server.podLabels`,
`values.spire-agent.podLabels`) and has no setting for the StatefulSet, DaemonSets and Deployments
themselves. `labels` and `annotations` cover all of it:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io \
  'labels.acme\.io/team=identity' 'labels.acme\.io/cost-center=42' \
  'annotations.acme\.io/owner=platform'
```

A dot inside a key is written `\.` on the command line, as above. A key or a label's value that Kubernetes
would not accept is refused when enabling. A value of digits only, or `true` or `false`, is taken as that text. They are put on:

- every object the two charts render, CRDs and cluster-scoped objects included;
- the pod template of every workload among them, so the pods carry them too;
- the objects the addon writes itself: the namespaces, Tornjak's NetworkPolicy and sign-in proxy, and the
  federation entries.

And not on:

- **The Jobs the chart runs as Helm hooks** at an install or an upgrade, with their ServiceAccounts and
  roles. Helm does not pass hooks through patches. Where an admission policy refuses those Jobs, turn them
  off with `values.global.installAndUpgradeHooks.enabled=false` and `values.global.deleteHooks.enabled=false`;
  the chart's documentation says what they repair.
- **The two namespaces once they exist.** KubeVela writes a namespace it shares only when it creates it, so
  `labels` reach the namespaces at the first enable and a later change does not. Label them yourself
  afterwards, or create them beforehand with `createNamespace=false`.
- **What the `spiffe-id` trait creates**, and the pods of applications: those belong to the application.
- The two ConfigMaps in which KubeVela keeps each release's record.

A label the chart already sets cannot be given another value, and neither can the Pod Security labels of
the namespaces: enabling, or the install, fails with `conflicting values`.

They work by patching what the charts render, which KubeVela's `helmchart` component can do from 1.12.0.
On an earlier KubeVela, enabling with any of these parameters is refused (`postRender ... field not
allowed`) and nothing is changed; without them the addon installs as it always did.

**Other patches.** `postRender.spire` and `postRender.crds` are handed, as they are, to the `postRender`
option of the component that installs that chart: kustomize patches, a CUE template, or both. KubeVela's
[post-render examples](https://github.com/kubevela/kubevela/tree/master/docs/examples/helmchart-postrender)
show their form. This is for
what neither a parameter nor `values` reaches, such as a toleration on an object the chart has no setting
for, or an image pinned by digest. The parameter, written as YAML to be readable; on the command line a list
entry is given as `'postRender.spire.kustomize.patches[0].patch=...'`:

```yaml
postRender:
  spire:
    kustomize:
      patches:
        - target: {kind: DaemonSet, name: spire-agent}
          patch: |
            - op: add
              path: /spec/template/spec/priorityClassName
              value: system-node-critical
```

Three things to know before using it:

- The addon does not check what a patch changes. A patch can move an object out of its namespace, drop a
  security context or rename the server, and the Pod Security levels and Tornjak's NetworkPolicy that the
  parameters set up would no longer fit.
- A patch that names an object stops matching, silently for kustomize, when a later chart version renames it.
- A CUE template of your own cannot be combined, for the same chart, with `labels` or `annotations`. Put
  the labels in your template, or use kustomize patches, which can.

`labels` and `annotations` have been checked on a cluster with KubeVela v1.12.0-alpha.4, the first pre-release with
the option;
`postRender` has been checked as far as the component receiving it unchanged.

## Golden paths

A component needs `spiffe-helper` or `spiffe-workload-api` to receive an identity, depending on how its software
consumes it. `spiffe-id` is optional on top: without it the component gets the cluster-wide default ID.

Neither the default ID nor the one `spiffe-id` gives is written by the application's author. See
[Who decides the identity](#who-decides-the-identity).

### Mutual TLS between two components, without changing them

Use this when the software reads a certificate and key from files, which is most of it: nginx, Envoy with file
certificates, Postgres, curl, anything with `--cert` and `--key` options.

`spiffe-helper` writes three files to `/var/run/secrets/spiffe` before the container starts, and rewrites them
when SPIRE renews the SVID:

| File | |
| --- | --- |
| `tls.crt` | the component's certificate |
| `tls.key` | its private key |
| `ca.crt` | the CA certificates to verify peers with |

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
spec:
  components:
    - name: ledger
      type: webservice
      properties:
        image: nginx:1.27-alpine
        # nginx reads certificates when it starts or reloads, so reload it whenever the file changes.
        cmd:
          - sh
          - -c
          - |
            (while sleep 5; do
               now=$(md5sum /var/run/secrets/spiffe/tls.crt)
               [ "$now" = "$last" ] || { nginx -s reload && last=$now; }
             done) &
            exec nginx -g 'daemon off;'
        ports:
          - port: 8443
            expose: true
      traits:
        - type: spiffe-id
          properties:
            # Put its Service's names in the certificate, so that clients can verify it.
            autoPopulateDNSNames: true
        - type: spiffe-helper
        - type: storage
          properties:
            configMap:
              - name: ledger-nginx
                mountPath: /etc/nginx/conf.d
                data:
                  default.conf: |
                    server {
                      listen 8443 ssl;
                      ssl_certificate         /var/run/secrets/spiffe/tls.crt;
                      ssl_certificate_key     /var/run/secrets/spiffe/tls.key;
                      ssl_client_certificate  /var/run/secrets/spiffe/ca.crt;
                      ssl_verify_client       on;
                      location / {
                        return 200 "ledger: balance 42 (client certificate $ssl_client_verify)\n";
                      }
                    }
    - name: teller
      type: worker
      properties:
        image: curlimages/curl:8.10.1
        cmd:
          - sh
          - -c
          - |
            cd /var/run/secrets/spiffe
            while true; do
              curl -sS --cert tls.crt --key tls.key --cacert ca.crt https://ledger:8443/
              sleep 5
            done
      traits:
        - type: spiffe-id
        - type: spiffe-helper
```

```shell
$ vela up -f mtls.yaml
$ vela logs payments --component teller
ledger: balance 42 (client certificate SUCCESS)
```

`ledger` refuses a client that presents no certificate from the trust domain, and `teller` refuses a server whose
certificate does not match the name it called.

Things to know:

- **The files change.** SVIDs last hours, and the helper rewrites the files at each renewal. Software that
  reads its certificate only at startup has to reload when the file changes, as nginx does above.
- **The first certificate has no Service names.** With `autoPopulateDNSNames`, SPIRE can add them only once the
  pod is ready and listed behind its Service, which is after the first certificate was issued. The certificate
  with the names follows within seconds, and a server that does not reload for it is refused by clients that
  check the name until it does.
- **Any user in the container can read the key** (`keyFileMode: "0644"`), so that the component works whatever
  user its image runs as. The volume is in memory and mounted only in the containers named in `containers`.
  The helper itself runs as user 65532 (`runAsUser`), not root, with what the `restricted` Pod Security level
  asks of a container. Set `keyFileMode: "0600"` when the component runs as that same user.
- **A change to the helper's properties restarts the component's pods**, because the helper reads its
  configuration when it starts.
- **This authenticates the trust domain, not a particular peer.** nginx above accepts any workload with an SVID.
  To accept only `teller`, the server has to check the client's SPIFFE ID, which is in the certificate's URI
  name. Envoy and the SPIFFE libraries do that; plain nginx cannot.
- Pick which containers get the files with `containers`, and where with `mountPath`. A name that is not one
  of the component's containers is not caught by the trait, which cannot see the component's containers when
  its properties are checked: the patch then adds a container of that name with nothing but the mount, and
  Kubernetes refuses the workload for a container without an image. The same holds for `spiffe-workload-api`.
- It is for Deployments, StatefulSets and DaemonSets. The helper is a sidecar that does not exit, so a Job
  with it would never complete; a Job takes its identity from the socket with `spiffe-workload-api`.

All of its properties:

| Property | Default | |
| --- | --- | --- |
| `mountPath` | `/var/run/secrets/spiffe` | Directory the files are mounted in, read-only. |
| `containers` | the first container | Containers of the component that get the files. |
| `certFileName`, `keyFileName`, `bundleFileName` | `tls.crt`, `tls.key`, `ca.crt` | Names of the certificate, key and trust bundle files. |
| `certFileMode`, `keyFileMode` | `0644` | Modes of the certificate and bundle, and of the key. JWT bundles and tokens follow them. |
| `includeFederatedDomains` | `false` | Add the bundles of federated trust domains to the bundle file. |
| `jwtSVIDs` | | Tokens to write, each with an `audience` and a `fileName`. |
| `jwtBundleFileName` | | Also write the keys that verify JWT SVIDs, as JWKS, under this name. |
| `runAsUser` | `65532` | User and group the helper runs as. Not root. |
| `image` | `ghcr.io/spiffe/spiffe-helper:0.12.4` | The helper image. |
| `resources` | | Resource requests and limits of the helper containers. |

- **Not for Jobs.** The helper keeps running to renew the files, so a Job's pod would never complete. A Job that
  needs an identity can use `spiffe-workload-api` and fetch it itself.

### A component that speaks SPIFFE itself

Use this when the software fetches its own SVIDs: a SPIFFE library
([go-spiffe](https://github.com/spiffe/go-spiffe), java-spiffe, py-spiffe), Envoy's SDS, or the `spire-agent`
CLI. They get rotation and peer ID checks for free, and need only the socket.

`spiffe-workload-api` mounts it at `/spiffe-workload-api/spire-agent.sock` and sets `SPIFFE_ENDPOINT_SOCKET`.
It applies to Deployments, StatefulSets, DaemonSets and Jobs, and not to CronJobs, whose pod template is in
another place than the trait patches. `spiffe-id` does apply to a CronJob, since it selects pods and patches
nothing, so a CronJob can be given an identity of its own and has to mount the socket itself, as under
[Workloads that are not KubeVela applications](#workloads-that-are-not-kubevela-applications).
Its properties are `mountPath` (default `/spiffe-workload-api`), `containers` (default the first container)
and `env` (default `true`; `false` leaves the variable unset):

```yaml
- name: whoami
  type: worker
  properties:
    image: ghcr.io/spiffe/spire-agent:1.16.0
    cmd: ["/opt/spire/bin/spire-agent", "api", "watch", "-socketPath", "/spiffe-workload-api/spire-agent.sock"]
  traits:
    - type: spiffe-workload-api
    - type: spiffe-id
      properties:
        ttl: 10m
```

```shell
$ vela logs whoami
SPIFFE ID:		spiffe://prod.acme.io/ns/default/app/whoami/component/whoami
SVID Valid Until:	...
```

### Who decides the identity

A SPIFFE ID is what other services check before they trust a caller, so it is worth only as much as the rule
that hands it out. In this addon that rule belongs to whoever enables the addon. Someone who can write an
Application can ask for an identity, and cannot choose it.

That holds for the traits. On a cluster shared by teams that do not trust each other it also needs KubeVela
itself locked down: see [On a shared cluster](#on-a-shared-cluster).

Without a format of your own, a pod gets:

| ID | When |
| --- | --- |
| `spiffe://<trustDomain>/ns/<namespace>/sa/<serviceAccount>` | it has no identity of its own, and `defaultIdentity` is on |
| `spiffe://<trustDomain>/ns/<namespace>/app/<application>/component/<component>` | its component has the `spiffe-id` trait |

Both take the namespace from the pod itself, so the namespace part of an ID always says where the workload
really runs. Who may deploy into a namespace is then who may hold its identities, which Kubernetes access
control already decides. Within their own namespace an author still picks the application and component names.

#### One format of your own

Set `identityTemplate` when enabling, and every ID on the cluster has that format: the default identity uses
it, and so does the `spiffe-id` trait. A component then gets the same ID with or without the trait, and the
trait only tunes it.

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io \
  'identityTemplate=spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/app/{{ or (index .PodMeta.Labels "acme.io/app") .PodSpec.ServiceAccountName }}'
```

That one gives `spiffe://prod.acme.io/ns/<namespace>/app/<value of the pod's acme.io/app label>`, and falls
back to the service account for a pod without the label.

How it works: SPIRE fills the template in for each pod when the pod starts, from what the cluster reports
about that pod. Nobody registers an application, and nothing is reviewed per application.

For example, two components in the namespace `finance`, each labelling its pods `acme.io/app`:

```yaml
components:
  - name: billing
    type: webservice
    properties:
      image: acme/billing:1.4
      labels:
        acme.io/app: billing
    traits:
      - type: spiffe-workload-api
  - name: ledger
    type: webservice
    properties:
      image: acme/ledger:2.0
      labels:
        acme.io/app: ledger
    traits:
      - type: spiffe-workload-api
      - type: spiffe-id
        properties:
          ttl: 10m
```

| Component | `spiffe-id` trait | ID |
| --- | --- | --- |
| `billing` | no | `spiffe://prod.acme.io/ns/finance/app/billing` |
| `ledger` | yes, for a 10-minute lifetime | `spiffe://prod.acme.io/ns/finance/app/ledger` |

The trait changed `ledger`'s certificate lifetime and left the shape of its ID alone. Had another team in the
namespace `sales` labelled its pods `acme.io/app: ledger`, it would have received
`spiffe://prod.acme.io/ns/sales/app/ledger`, a different identity.

Rules for the format:

- It is a Go template over what the cluster says about the pod: `.TrustDomain`, `.ClusterName`, `.PodMeta`
  (name, namespace, labels, annotations), `.PodSpec`, `.NodeMeta` and `.NodeSpec`. Nothing else is visible to
  it: not the Deployment, not namespace labels, not a registry of applications.
- **Keep the pod's namespace in it.** An author sets their own pod's labels, so a format built from labels
  alone lets any namespace claim any ID. Enabling fails for a format without `.PodMeta.Namespace`. That
  check looks for the text and catches a format that forgot the namespace; it does not prove that the
  namespace ends up in every ID, so read a format of your own with that in mind.
- **It has to give every pod a valid ID.** A label that is missing renders as nothing and the pod gets no
  identity, which shows as a render failure in the status of the `ClusterSPIFFEID`. Give it a fallback, as above.
- **Choose it before workloads depend on it.** Changing it changes every ID. A running application takes the
  new format from the trait the next time it is changed and deployed, not at once.

Trade-offs of handing out identities this way:

- **An application cannot name itself.** There is no property for the ID, and a manifest that sets one is
  refused. A workload that needs a particular ID goes through the platform team.
- **The format decides how fine-grained identities are.** One built from a label gives every pod with that
  label in a namespace the same ID, whichever component it belongs to. That can be what you want, as with
  several components that act as one service, but it is the format's choice and not the application's.
- **Labels are the author's.** Within their own namespace, an author can give a pod any label the format
  reads. The namespace is the boundary an ID guarantees; inside it, teams that share a namespace share trust.
- **A workload that moves namespace gets a new ID**, and so does one deployed to a second cluster with another
  trust domain. Services that authorise by ID have to expect that.
- **The trait reaches the application's own namespace only.** A component that a topology policy deploys to
  another namespace gets the default identity there, in the same format but without the trait's settings.

#### What the trait is for

`spiffe-id` creates a `ClusterSPIFFEID` for the component's pods. It finds them by the `app.oam.dev/name` and
`app.oam.dev/component` labels, which KubeVela's built-in component types put on them, in the application's
namespace only. Its properties tune the identity and do not rename it:

| Property | |
| --- | --- |
| `autoPopulateDNSNames` | Add the names of the Services that select the pod to the certificate. A server needs the names its clients call it by. |
| `ttl`, `jwtTTL` | Longest lifetime of the X.509 and JWT SVIDs. |
| `federatesWith` | Trust domains whose bundles the component also receives. Each has to be one the addon federates with. |
| `workloadSelectors` | Extra SPIRE selectors, such as `k8s:container-name:app`, to give the identity to some of the pod's containers only. |

`vela status <app>` shows how many pods the identity selected, and reports the trait unhealthy when SPIRE
rejects an entry.

A property the trait does not have, such as an ID or a namespace, is refused when the Application is applied,
and so is a trust domain in `federatesWith` that the addon does not federate with. With no federation set,
the trait has no `federatesWith` at all.

The trait's definition is generated when the addon is enabled, so that it carries the format you set.
`vela show spiffe-id` shows it as installed.

A workload that needs an ID outside the format, such as a fixed name a partner already expects, is a case for
the platform team: they write that one `ClusterSPIFFEID` by hand, as shown under
[Workloads that are not KubeVela applications](#workloads-that-are-not-kubevela-applications).

#### On a shared cluster

The traits give an author no way to take another workload's identity. KubeVela does, unless you close it.

By default KubeVela applies everything in an Application with its own rights, which cover the whole cluster,
whoever wrote the Application. So an author who may create Applications in one namespace can:

- **write a `ClusterSPIFFEID` of their own** with a component that takes raw objects, such as `k8s-objects`,
  and give their pods any ID in the trust domain, another namespace's included;
- **place a pod in another namespace** with a topology policy, where it receives that namespace's identities.

Neither goes through this addon's definitions, and both work on a default KubeVela install. This is true of
any cluster-scoped resource and not only of SPIRE's, but here it decides who can be whom. If everyone who may
create Applications on the cluster is trusted alike, nothing needs doing. Otherwise choose one of these:

| Option | What it does | Covers | Cost |
| --- | --- | --- | --- |
| **Application authentication** | KubeVela applies each Application's resources as its author and not as itself (`authentication.enabled` on the vela-core chart, the `AuthenticateApplication` feature gate). An author without the right to create a `ClusterSPIFFEID`, or to deploy into another namespace, is refused. | Everything an Application can create, not only identities | Every author needs Kubernetes RBAC for what their Applications create |
| **Definition permissions**, alongside Application authentication | Authors may use only the definitions they were granted (`authorization.definitionValidationEnabled`, the `ValidateDefinitionPermissions` feature gate). Grant the application traits and component types, and withhold the ones that take raw objects. | Which building blocks an author has | A grant to maintain per team |
| **An admission policy** (Kyverno, Gatekeeper, or a Kubernetes `ValidatingAdmissionPolicy`) | Rules outside any Application, checked by the API server. See below. | What the rules name | The rules to write and keep current |
| **A KubeVela global policy** | A `PolicyDefinition` marked global in `vela-system` is applied to every Application; one that fails to render stops the Application being deployed. | What the policy checks | Alpha: off by default, behind the `EnableGlobalPolicies` and `EnableApplicationScopedPolicies` feature gates. Made to change Applications more than to refuse them. On KubeVela 1.11 an Application can opt out with an annotation unless the vela-core chart has `controllerArgs.allowSkipGlobalPolicies=false`, so set that or the policy is not a control. |

Application authentication removes the cause, where the others close the routes you name. It has a
consequence for this addon: **with it on, an author cannot use the `spiffe-id` trait.** The trait creates a
`ClusterSPIFFEID`, KubeVela now creates it as the author, and the author has no right to. Do not grant that
right to make the trait work: whoever may create a `ClusterSPIFFEID` may write any identity. On such a cluster
set `identityTemplate` and let the default identity give every pod its ID, which needs no trait. The traits
that only consume an identity, `spiffe-helper` and `spiffe-workload-api`, are not affected. What is given up
is the trait's own settings: a lifetime, Service DNS names or a federated domain for one component.

Use the other options when turning authentication on is not possible, or beside it.

With an admission policy, two rules do the work, and they are worth having together:

1. **On Applications**, where the request still carries its author. Allow authors a list of component, trait
   and workflow step types, and refuse a topology policy that names a namespace other than the Application's
   own. Make it a list of what is allowed and not of what is forbidden: `k8s-objects` is one way to write a
   raw object, and `ref-objects`, a `helmchart` component pointed at any chart, and workflow steps such as
   `apply-object` are others.
2. **On SPIRE's resources**, as a backstop for a route the first rule missed. These arrive as KubeVela's own
   service account whoever wrote the Application, so the rule checks what they say: a `ClusterSPIFFEID` it
   creates has to look like one the `spiffe-id` trait wrote: the format you set, a namespace selector that
   names only the namespace KubeVela recorded for the Application (its `app.oam.dev/namespace` label), and no
   DNS names written by hand. The format alone is not enough, because a resource with the right format and
   wider selectors would still hand identities to pods its author does not own. A
   `ClusterFederatedTrustDomain` or `ClusterStaticEntry` is refused unless it belongs to this addon's own
   Application. With `identityTemplate` set, the trait writes that one string into every `ClusterSPIFFEID`,
   so the rule can ask for an exact match.

### Authenticating to a cloud provider or Vault

Use this to replace static cloud credentials. The workload gets a JWT-SVID for an audience; the cloud verifies it
against SPIRE's OIDC discovery document and returns short-lived credentials.

1. Install with the discovery provider, and an issuer URL the cloud can reach over HTTPS:

   ```shell
   vela addon enable experimental/spire trustDomain=prod.acme.io \
     oidcDiscoveryProvider=true jwtIssuer=https://oidc.prod.acme.io
   ```

   Exposing the provider at that URL, with a certificate the cloud trusts, is up to you: an Ingress or Gateway
   through `values.spiffe-oidc-discovery-provider`.
2. Register the issuer with the cloud as an OIDC identity provider, and write the trust policy against the
   token's subject, which is the SPIFFE ID.
3. Have the helper write the token:

   ```yaml
   traits:
     - type: spiffe-id
     - type: spiffe-helper
       properties:
         jwtSVIDs:
           - audience: sts.amazonaws.com
             fileName: aws.jwt
   ```

   The component then finds it at `/var/run/secrets/spiffe/aws.jwt`. For AWS, point
   `AWS_WEB_IDENTITY_TOKEN_FILE` at it and set `AWS_ROLE_ARN`.

### Trusting another trust domain

Use this when workloads in two trust domains, such as two organisations or two clusters with separate SPIRE
servers, have to verify each other.

Which domains to trust is decided for the whole SPIRE server, so it is a parameter of the addon and not
something an application can add. Each domain goes under a name of your choosing, here `partner`, made of
lowercase letters, digits, hyphens and dots:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io \
  federation.partner.trustDomain=partner.example \
  federation.partner.bundleEndpointURL=https://spire.partner.example/bundle \
  federation.partner.profile=https_web
```

| | |
| --- | --- |
| `trustDomain` | The trust domain to federate with. |
| `bundleEndpointURL` | HTTPS URL where it publishes its bundle. |
| `profile` | `https_spiffe` (the default): the endpoint is verified by its SVID. It needs `endpointSPIFFEID`, usually `spiffe://<trustDomain>/spire/server`, and for the first contact the domain's bundle, given as JSON in `trustDomainBundle` unless the server has it another way. `https_web`: the endpoint is verified by a certificate from a public CA. |

A component that lists the domain in `federatesWith` then receives its bundle, and `includeFederatedDomains`
adds it to `ca.crt`. A domain the addon does not federate with is refused when the Application is applied:

```yaml
components:
  - name: gateway
    type: webservice
    properties:
      image: nginx:1.27-alpine
    traits:
      - type: spiffe-id
        properties:
          federatesWith: [partner.example]
      - type: spiffe-helper
        properties:
          includeFederatedDomains: true
```

The other side has to do the same towards you, and your bundle endpoint has to be reachable from there.
`values.spire-server.federation.enabled=true` turns the endpoint on, on port 8443 of the server's Service;
getting that port to the other side, with a NodePort, a load balancer, an Ingress or a Gateway, is up to you
(`values.spire-server.service.type`, `values.spire-server.federation.ingress`).

With `https_spiffe`, each side needs the other's bundle once, to verify the endpoint the first time. Read it
from the other side's server:

```shell
kubectl -n spire-server exec spire-server-0 -c spire-server -- \
  /opt/spire/bin/spire-server bundle show -format spiffe > partner-bundle.json
```

and pass it as `trustDomainBundle` with the endpoint's ID. On the command line the bundle's commas have to be
escaped, and it must not begin with `{`, which `vela` reads as the start of a list; a leading space does:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io \
  federation.partner.trustDomain=partner.example \
  federation.partner.bundleEndpointURL=https://spire.partner.example:8443 \
  federation.partner.endpointSPIFFEID=spiffe://partner.example/spire/server \
  "federation.partner.trustDomainBundle= $(jq -c . partner-bundle.json | sed 's/,/\\,/g')"
```

After that the server keeps the bundle current itself. `spire-server federation list` on the server shows the
relationship, and its log says `Bundle refreshed` each time it fetches the other side's bundle.

If SPIRE cannot fetch the other domain's bundle, the component gets **no identity at all**, and with
`spiffe-helper` its pod waits in the init container. `vela status` shows it as an entry failure on `spiffe-id`.

### More than one cluster

The addon is one Application on a KubeVela control plane, so a control plane has **one** SPIRE configuration:
one trust domain and one `clusterName`. Enabling it again with other parameters does not add a second
install. It replaces the first.

Installing on more than one cluster from one control plane has not been tested. What follows is how the addon
is written to behave; check it on your clusters, in particular that the chart is installed on each cluster
and not only on the control plane's own.

What `clusters` does:

- **Left empty**, SPIRE is installed with that one configuration on every cluster the control plane manages,
  including clusters that join later. Each gets its own server with its own keys, so although they carry the
  same trust domain name, a workload on one cluster does not trust a workload on another.
- **Naming clusters** installs it on those only. An Application that the control plane deploys to a cluster
  without SPIRE cannot use the `spiffe-id` trait there, because that cluster does not have SPIRE's resources.
- **Changing it moves SPIRE.** A cluster that is no longer named loses its SPIRE, and with it the CRDs and
  every identity on that cluster.

So choose by what the clusters should be to each other:

- **Clusters with their own trust domains, federated**, which is the usual choice: enable the addon from each
  cluster's own control plane, with that cluster's `trustDomain` and `clusterName` and `clusters={local}`,
  and federate them as described under [Trusting another trust domain](#trusting-another-trust-domain). One
  control plane cannot give several clusters different trust domains.
- **Clusters that are one trust domain in fact**: install on all of them from one control plane and give
  the servers a common upstream authority (`values.spire-server.upstreamAuthority`).

### Workloads that are not KubeVela applications

What the addon installs is an ordinary SPIRE, so any pod on the cluster can use it: a Deployment applied with
`kubectl`, a Helm chart, an operator's pods. Only the traits need KubeVela; without them you write the few lines
they would have rendered.

With `defaultIdentity` on, a pod is already entitled to
`spiffe://<trustDomain>/ns/<namespace>/sa/<serviceAccount>`, unless it is in a namespace the chart leaves
out: SPIRE's own, `kube-system`, `kube-public`, `local-path-storage` and those named `openshift-*` or
`ibm-*`. The same namespaces are left out for the `spiffe-id` trait. To receive it, the pod mounts the Workload API
socket, which is all the `spiffe-workload-api` trait does:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: shop
spec:
  selector:
    matchLabels:
      app: api
  template:
    metadata:
      labels:
        app: api
    spec:
      containers:
        - name: api
          image: registry.acme.io/shop/api:1.0
          env:
            - name: SPIFFE_ENDPOINT_SOCKET
              value: unix:///spiffe-workload-api/spire-agent.sock
          volumeMounts:
            - name: spiffe-workload-api
              mountPath: /spiffe-workload-api
              readOnly: true
      volumes:
        - name: spiffe-workload-api
          csi:
            driver: csi.spiffe.io
            readOnly: true
```

For an identity of its own, a cluster administrator creates a `ClusterSPIFFEID`. **It has to
carry the class `vela-spire`**: the controller manager this addon installs ignores a resource without it, and
nothing reports that it was ignored.

```yaml
apiVersion: spire.spiffe.io/v1alpha1
kind: ClusterSPIFFEID
metadata:
  name: shop-api
spec:
  className: vela-spire
  spiffeIDTemplate: spiffe://{{ .TrustDomain }}/shop/api
  podSelector:
    matchLabels:
      app: api
  namespaceSelector:
    matchLabels:
      kubernetes.io/metadata.name: shop
```

The same goes for a `ClusterFederatedTrustDomain` written by hand.

Software that needs certificate files rather than the socket needs the [spiffe-helper](https://github.com/spiffe/spiffe-helper)
init container, sidecar and configuration added to the pod. That is the part the `spiffe-helper` trait saves the
most work on; `vela dry-run` on an application that uses it shows exactly what to add.

### A web UI: Tornjak

[Tornjak](https://github.com/spiffe/tornjak) shows a SPIRE server's agents and identities, and can create
registration entries. `tornjak.enabled=true` adds its backend to the SPIRE server pod and its frontend as a
Deployment, on each cluster; each shows that cluster's server only.

The backend can mint identities and has no access control of its own. The chart's Keycloak settings
(`spire-server.tornjak.config.userManagement`) do not add any: with chart 0.31.1 the backend still answers
requests that carry no token. So the addon puts the sign-in in front of Tornjak instead.

#### Behind your identity provider (Okta, Keycloak, Entra ID, Dex, any OIDC provider)

An [oauth2-proxy](https://oauth2-proxy.github.io/oauth2-proxy/) serves the frontend and the backend on one
hostname to signed-in users only, and a NetworkPolicy lets nothing but the proxy reach the backend.

1. Register a web application with the provider. Its sign-in redirect URI is `https://<host>/oauth2/callback`.
   With Okta that is an OIDC "Web Application" integration; the issuer is `https://<org>.okta.com`, or
   `https://<org>.okta.com/oauth2/default` with the default authorization server.
2. Put its client secret, and a random cookie secret, in a Secret in the server's namespace. If the namespace
   does not exist yet, enable the addon once without Tornjak first.

   ```shell
   kubectl -n spire-server create secret generic tornjak-oidc \
     --from-literal=client-secret=<client secret> \
     --from-literal=cookie-secret=$(openssl rand -hex 16)
   ```
3. Enable:

   ```shell
   vela addon enable experimental/spire trustDomain=prod.acme.io \
     tornjak.enabled=true \
     tornjak.auth.issuerURL=https://acme.okta.com/oauth2/default \
     tornjak.auth.clientID=0oa1b2c3d4 \
     tornjak.auth.secretName=tornjak-oidc \
     tornjak.auth.host=tornjak.acme.io \
     'tornjak.auth.allowedGroups[0]=spire-admins' \
     tornjak.auth.ingressClassName=nginx
   ```
4. Point DNS for the host at your ingress controller and open `https://tornjak.acme.io`.

| `tornjak.auth` parameter | Default | |
| --- | --- | --- |
| `issuerURL`, `clientID`, `secretName`, `host` | required | As above. |
| `ingressClassName` | the cluster's default | Class of the Ingress created for `host`. |
| `tlsSecretName` | | TLS Secret for `host`. Without it the ingress controller serves its default certificate. |
| `emailDomains` | | Email domains allowed to sign in. `["*"]` allows every user the provider authenticates. |
| `allowedGroups` | | Groups allowed to sign in. The ID token needs a `groups` claim: with Okta, add a groups claim to the application and `groups` to `scope`. |
| `scope` | `openid email profile` | Scopes requested at sign-in. |
| `extraArgs` | | Extra oauth2-proxy flags. |
| `image` | `quay.io/oauth2-proxy/oauth2-proxy:v7.15.6` | The proxy image. |

Everyone who may sign in gets all of Tornjak, including creating entries: the proxy decides who gets in, not what
they may do. So who that is has to be said: enabling fails unless `emailDomains`, `allowedGroups` or both
name someone, and an empty list names nobody. Keep the set small.

The NetworkPolicy protects the backend only if the cluster's network plugin enforces NetworkPolicies. Check that
it does: from any other pod, `curl -m 5 http://spire-tornjak-backend.spire-server:10000/` should fail to connect.

The policy allows every port of the server but the backend's two, which it writes as port ranges (`endPort`).
The network plugin has to support those, as Calico and Cilium do. One that enforces NetworkPolicies but not
port ranges would open only the first port of each range, and the agents could no longer reach the server
once Tornjak is installed, with or without a sign-in.

NetworkPolicies add up: if another policy selects the SPIRE server pods and allows ports 10000 or 10443, that
traffic is allowed as well. Do not add one that does.

The policy recognises the proxy by a pod label, so a pod in the server's namespace carrying that label would be
let through too. Allow only platform administrators to create pods in that namespace.

#### Without a sign-in

Without `tornjak.auth`, the addon creates no Ingress, so nothing is exposed outside the cluster, and the
NetworkPolicy still closes the backend's ports to every pod. The frontend's Service does answer pods inside the
cluster: it serves the web page, which can do nothing without the backend. Reach both with a port-forward,
which does not come through the pod network.
The frontend, in your browser, calls the backend at `tornjak.apiServerURL`. Its default,
`http://localhost:10000`, is the port-forward below; change it only to forward the backend to another local
port. An address behind an Ingress, a load balancer or a NodePort does not work: the NetworkPolicy lets no
such traffic through to the backend. It is not used with `tornjak.auth`. Forward both parts and open
http://localhost:3000:

```shell
kubectl -n spire-server port-forward svc/spire-tornjak-backend 10000:10000 &
kubectl -n spire-server port-forward svc/spire-tornjak-frontend 3000:3000
```

Whoever may port-forward into the server's namespace has all of Tornjak, and the same holds for the network
plugin as with a sign-in: the policy closes nothing where NetworkPolicies are not enforced.

## Operating it

- **See what was issued:** `kubectl get clusterspiffeids` lists identities with the pods each selected.
- **A pod is stuck in `Init` with `spiffe-helper-init`:** SPIRE has no identity for it. Check
  `vela status <app>`, then `kubectl logs -n spire-server spire-server-0 -c spire-controller-manager`.
- **`vela status <app>` says SPIRE has not reported on an identity:** the controller manager has not written
  the identity's status. If it stays that way, look at the controller manager's log, as above.
- **Upgrade or change parameters:** `vela addon upgrade experimental/spire <parameters>`. An upgrade keeps
  every parameter given before and changes the ones you name, so a parameter can be given another value and
  cannot be taken away. `vela addon enable` on an addon that is already enabled does the opposite: it
  replaces them all, and what you leave out goes back to its default, replicas and database settings
  included. Use `upgrade` to change, and `enable` only with the full list.
- **A server pod that could not start stays down after its setting is corrected.** A wrong image or setting
  leaves the pod unable to start, and Kubernetes does not replace it once the setting is put right: a
  StatefulSet leaves a pod that never became ready where it is. What to do depends on the number of server
  replicas, and `restartOnUpgrade` follows it unless you set it:
  - **One replica** (the default). That pod is all of SPIRE, so `restartOnUpgrade` is on: each upgrade of the
    addon that changes what the chart is given restarts the server, the agents and the CSI driver, and
    correcting the setting with another upgrade brings the server back in well under a minute. Workloads are
    not restarted; they keep the identities they hold and reconnect to the agent. The agents and CSI drivers
    of every node restart together, though, so for those seconds no pod on the cluster can fetch or renew an
    identity, and a pod that starts then waits for its volume. On a large cluster, set
    `restartOnUpgrade=false` and delete a stuck server pod by hand instead. The restart happens at every
    try: while an upgrade keeps failing, KubeVela keeps trying it, and the pods are restarted each time.
    That is why it is off with `waitForReady`, where a try fails whenever the pods are not ready in time;
    with the wait, a stuck server pod is deleted by hand, or the correcting upgrade is given
    `restartOnUpgrade=true`.
  - **Several replicas** (`values.spire-server.replicaCount`, with an external database).
    `restartOnUpgrade` is off, because an upgrade already replaces the replicas one at a time and a wrong
    setting stops only the first one it reaches, while the others keep serving. Restarting would stop all of
    them at once, for some seconds at every upgrade and for good at an upgrade with a wrong setting. After
    correcting the setting, delete the one replica that is stuck and its StatefulSet brings it back:

    ```shell
    kubectl -n <serverNamespace> get pods -l app.kubernetes.io/name=server
    kubectl -n <serverNamespace> delete pod <the one that is not ready>
    ```

    The label is the chart's own; it differs if you renamed the server with `values.spire-server.nameOverride`.
- **With no server running, changes to SPIRE's resources may stop too.** The controller manager runs in the
  server's pod, and its webhook checks every `ClusterSPIFFEID`. The chart turns that webhook strict after an
  install or upgrade, and KubeVela, applying the chart's resources again, turns it lenient: which one holds at
  a given moment is not something to rely on. While it is strict and no replica is up, the addon's upgrade is
  reported as failed and applications that use `spiffe-id` cannot be changed, until a server is back. While
  it is lenient, a `ClusterSPIFFEID` is accepted unchecked when no server answers, and the controller manager
  reports what is wrong with it later, in its status.
- **With `waitForReady`, a broken upgrade is slower to get past.** KubeVela retries it, each try waiting up to
  five minutes for the pods, and a corrected upgrade or a disable takes effect after the tries ahead of it:
  about a quarter of an hour when it was tried.
  The same five minutes bound a hook of the chart that cannot finish, with or without the wait.
- **Enabling fails after the addon was disabled in a failed state.** If a Helm operation had failed when the
  addon was disabled, the release's records stay behind, and the next enable runs as an upgrade of something
  that is not there and keeps failing. Remove the records from the server's namespace, `spire-server` unless
  you set `serverNamespace`, then enable again:

  ```shell
  kubectl -n <serverNamespace> delete secret -l owner=helm,name=spire
  ```
- **Do not change `trustDomain` with an upgrade.** The server keeps the entries it made, and refuses to start
  with a trust domain other than theirs: it crash-loops, the upgrade may be reported as failed, and nothing is
  renewed until it is put right. Setting the old trust domain again brings the server back. To move to a new
  one, disable the addon, delete the server's data, which is the PersistentVolumeClaim in the server's
  namespace, and enable it again. That replaces the server's keys and every identity.
- **Disable:** `vela addon disable spire`. It is refused while applications use `spiffe-helper` or
  `spiffe-workload-api`, and **not** for applications that use only `spiffe-id`, which is generated and so not
  among the definitions KubeVela checks. Look for those yourself before disabling. Workloads stop receiving
  identities, and the namespaces are kept. The CRDs go too, and with them every `ClusterSPIFFEID`.

## Limits

- `ClusterSPIFFEID` and `ClusterFederatedTrustDomain` are cluster-scoped, and whoever may create them can mint
  any identity in the trust domain or add a trusted one. The definitions here do not hand that on, but a
  default KubeVela install does, to anyone who may create Applications. On a cluster shared by teams that do
  not trust each other, close it as described under [On a shared cluster](#on-a-shared-cluster).
- An ID from `spiffe-id` reaches pods in the application's own namespace. A component that a topology policy
  deploys to another namespace gets the default ID there.
- The definitions use the controller manager class `vela-spire`, which this addon sets, so they work only with
  the SPIRE this addon installs.
- The server runs as one replica with an embedded database. For high availability, give it an external
  database and more replicas through `values`, and its password through [`valuesFrom`](#secrets). The chart's
  defaults then still need attention for production, all through `values`: nothing spreads the replicas over
  nodes or zones (`spire-server.topologySpreadConstraints`), there is no disruption budget, and each replica
  keeps a volume for its keys.
- Nothing SPIRE runs has resource requests, a priority class or tolerations by default. Agents and CSI drivers
  therefore do not run on tainted nodes, where pods that mount the socket then wait in `ContainerCreating`,
  and they are among the first evicted from a node under pressure. Set them through `values`;
  `values.global.spire.recommendations.priorityClassName=true` gives the node parts a system priority class.

Complete examples are in [examples/spire](https://github.com/kubevela/catalog/tree/master/examples/spire).
