---
title: cert-manager
---

The cert-manager addon installs [cert-manager](https://cert-manager.io), which issues and renews TLS certificates from
Let's Encrypt and other ACME servers, your own CA, or self-signed. It gives application teams two definitions, the
[`cert-manager/v1alpha1/issuer`](#issuer) component and the [`cert-manager/v1alpha1/certificate`](#certificate) trait,
and the platform an opt-in policy for [choosing issuers per namespace](#a-namespace-chooses-its-issuer). Each has its
own reference page, linked from the [addon's overview](/addons/catalog/cert-manager/).

The two definitions are the `v1alpha1` API line of the `cert-manager` crate, so an Application names each one in full,
as `cert-manager/v1alpha1/issuer`, which stays on that line when a later one ships beside it. A bare `issuer` is refused,
naming the full type to use; the installed definition is `cert-manager-v1alpha1-issuer`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

:::info
Version 3.0.0 of the addon needs KubeVela 1.12 or later. It installs cert-manager with the built-in
[`helmchart`](/docs/next/end-user/components/references#helmchart) component and no longer needs the fluxcd addon. Coming from 2.x? See
[Upgrading from 2.x](#upgrading-from-2x).
:::

## Install

```shell
vela addon enable cert-manager
```

This installs cert-manager chart `v1.21.3` from `https://charts.jetstack.io` into the `cert-manager` namespace, on every
cluster KubeVela manages. Check it is running:

```shell
vela status addon-cert-manager -n vela-system
```

The addon needs Kubernetes 1.33 or later, the oldest release cert-manager 1.21 supports, and KubeVela 1.12 or later:
from 1.12, the `helmchart` component installs a release on each cluster a topology picks, rather than on the hub. On
KubeVela 1.11, enable the previous version instead:

```shell
vela addon enable cert-manager --version 2.2.0
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/cert-manager/parameters) page.

A parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter is a free-form override of the [chart's values](https://artifacthub.io/packages/helm/cert-manager/cert-manager/1.21.3?modal=values),
applied over what the parameters set, e.g. `values.podDnsPolicy=None`. Nothing checks it, so use it at your own risk.

The addon installs and upgrades the chart's CRDs with it, and keeps them when the addon is disabled, so certificates
already issued survive. Set `keepCRDs=false` to have them removed with the addon.

### Installing with Flux or Argo CD

By default the chart installs with KubeVela's built-in `helmchart` component. If your platform runs its charts through
Flux or Argo CD, the addon can hand cert-manager to them instead, and you keep their drift detection, history and
dashboards:

| `installWith` | The addon creates | Needs |
| --- | --- | --- |
| `vela` (default) | The Helm release, through `helmchart` | Nothing else |
| `flux` | A `HelmRepository` and a `HelmRelease` in `vela-system` | The fluxcd addon 4.0.0 or later (Flux 2.3 or later, for HelmRelease v2): its source and helm controllers |
| `argo` | An Argo CD `Application` in the `argocd` namespace, syncing automatically | The argocd addon 1.0.0 or later (Argo CD 3.1 or later) |

```shell
vela addon enable cert-manager installWith=flux
```

Choosing `flux` makes the addon depend on the fluxcd addon 4.0.0 or later, and `argo` on the argocd addon 1.0.0 or
later, which `vela addon enable` installs first if they are missing. Otherwise the addon depends on neither. Both
versions are in the experimental registry for now, so add it first:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
```

With an older fluxcd or argocd already enabled, enabling is refused rather than handing the chart to a Flux or Argo CD
that cannot apply it: upgrade that addon first. Every installer keeps the Helm release in the target namespace under the same name: `cert-manager`,
or `releaseName` if you set it.

#### Switching installer

| From | To | What happens |
| --- | --- | --- |
| `helm install`, or `vela` | `flux` | Flux adopts the release in place. |
| `flux` | `argo` | Flux uninstalls the release when its HelmRelease goes, and Argo CD installs again: cert-manager is down for a few seconds. Certificates and CRDs are kept. |
| `argo` | `vela` | Not supported yet: Helm refuses objects Argo CD applied. |

`vela addon upgrade` keeps the parameters you set before, so to install the chart after `chartInstall=false`, pass `chartInstall=true` too.

## Already running cert-manager

| You installed cert-manager with | Enable the addon with |
| --- | --- |
| `helm install cert-manager` into the `cert-manager` namespace | The defaults. The addon adopts the Helm release in place, with no reinstall. |
| Anything else: your own Flux or Argo CD app, OLM, your cloud provider | `chartInstall=false`. The addon installs the definitions only, and the install stays where it is. |

```shell
vela addon enable cert-manager chartInstall=false
```

With `chartInstall=false` the addon does not check which version you run. The definitions use `cert-manager.io/v1`, which
every cert-manager release since 1.0 serves.

### Chart version

Each version of the addon pins the cert-manager chart it was tested with, and `vela addon upgrade cert-manager` moves
you to the next pinned version. To take a cert-manager patch release before the addon does, or to install from a
mirror:

```shell
vela addon enable cert-manager version=v1.21.4 chart.repoURL=https://charts.example.com/jetstack
```

`version` also takes a range, such as `~v1.21.0` for every patch of 1.21:

```shell
vela addon enable cert-manager 'version=~v1.21.0'
```

A range takes the newest chart in it each time the addon's Application reconciles, so cert-manager upgrades in place
when a new chart is published, without an addon upgrade. That is why the default is an exact version. The range must
stay within one major, so `^v1.21` and `~v1.21.0` are taken and `>=v1.20.0` is refused. Every installer reads a range
from a chart repository; from an `oci://` one the `vela` installer takes the version exactly, so a range is refused
there. With `vela`, a range starting with a digit, such as `1.21.x`, is cached for a day, and one starting with `^` or
`~` for five minutes, so a new chart can take that long to arrive.

A version other than the pinned one is yours to test: the definitions are checked against the pinned one. The addon
refuses anything older than `v1.15.0`, the first chart with the `crds.enabled` and `crds.keep` values it sets; an older
chart would install cert-manager without its CRDs.

## Issuer

An issuer is where certificates come from. The `cert-manager/v1alpha1/issuer` component creates an Issuer in the Application's namespace, or
with `scope: cluster` a ClusterIssuer, which every namespace can sign with. A ClusterIssuer serves the whole cluster, so it
is usually the platform team's, and is made only when asked for. The component takes exactly one of `acme`,
`selfSigned` or `ca`.

### Let's Encrypt over HTTP-01

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: letsencrypt
  namespace: vela-system
spec:
  components:
    - name: letsencrypt
      type: cert-manager/v1alpha1/issuer
      properties:
        scope: cluster
        acme:
          email: ops@example.com
          http01:
            ingressClassName: traefik
```

`server` defaults to Let's Encrypt production. Use `server: staging` while you test, since production rate-limits
failed orders, or give the directory URL of another ACME server. To route the challenge through a Gateway rather than an
ingress class, use `http01.gateway: {name: public, namespace: gateways}`.

### Let's Encrypt over DNS-01

DNS-01 is needed for wildcard certificates. Create the credentials as a Secret first. For a ClusterIssuer, cert-manager
reads it from its own namespace; for an Issuer, from the Issuer's:

```shell
kubectl create secret generic cloudflare -n cert-manager --from-literal=api-token=<token>
```

```yaml
    - name: letsencrypt-dns
      type: cert-manager/v1alpha1/issuer
      properties:
        scope: cluster
        acme:
          email: ops@example.com
          dns01:
            cloudflare:
              apiTokenSecretRef:
                name: cloudflare
                key: api-token
```

For Route53, give `dns01.route53.region`. Leave out `accessKeyIDSecretRef` and `secretAccessKeySecretRef` to use the
pod's own AWS credentials (IRSA or EKS Pod Identity).

### Self-signed and CA

```yaml
    - name: selfsigned
      type: cert-manager/v1alpha1/issuer
      properties:
        selfSigned: {}
    - name: internal-ca
      type: cert-manager/v1alpha1/issuer
      properties:
        ca:
          secretName: internal-root-ca   # holds tls.crt and tls.key
```

The component is healthy once cert-manager reports the issuer `Ready`; until then its status message is cert-manager's
own, such as `Failed to register ACME account`. Its details give the `kind` it made and, for ACME, the `account` URI and
`email` registered.

## Certificate

The `cert-manager/v1alpha1/certificate` trait asks an issuer for a certificate for its component:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
spec:
  components:
    - name: shop
      type: webservice
      properties:
        image: shop:1.0
      traits:
        - type: cert-manager/v1alpha1/certificate
          properties:
            dnsNames: [shop.example.com]
            issuerRef:
              name: letsencrypt
```

| Property | Default | Description |
| --- | --- | --- |
| `dnsNames` | required | Host names the certificate covers. |
| `secretName` | `<component>-tls` | Secret the certificate and key are written to. |
| `issuerRef.name` | the [default issuer](#the-default-issuer) | Issuer to use. |
| `issuerRef.kind` | `ClusterIssuer` | `ClusterIssuer`, or `Issuer` for one in the Application's namespace. |
| `duration` | the issuer's | Lifetime to request, e.g. `2160h`. |
| `renewBefore` | cert-manager's | How long before expiry to renew, e.g. `360h`. |

The trait is healthy once the certificate is issued, and its status details carry `secretName`, so a gateway or ingress
trait can point at it, along with `notAfter`, `renewalTime` and `revision`. While issuance fails, the message is
cert-manager's reason and the count of failed attempts, and the details add `lastFailureTime`.

## The default issuer

Most teams should not need to know which issuer the platform uses. A `cert-manager/v1alpha1/certificate` trait without `issuerRef` uses the
ClusterIssuer named `default`, unless its namespace names another (see
[A namespace chooses its issuer](#a-namespace-chooses-its-issuer)), so the platform team creates its default issuer
under that name:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: default-issuer
  namespace: vela-system
spec:
  components:
    - name: default
      type: cert-manager/v1alpha1/issuer
      properties:
        scope: cluster
        acme:
          email: ops@example.com
          http01:
            ingressClassName: traefik
```

Until a ClusterIssuer named `default` exists, a certificate that relies on it stays not ready, with cert-manager's
message in the trait status.

### A namespace chooses its issuer

The `cert-manager-default-issuer` global policy lets a namespace pick another issuer with an annotation, for the
certificates of every Application in it that names none. A global policy runs for every Application on the cluster, so
it is opt-in. It needs global policies enabled in vela-core, and enabling the addon with `namespaceIssuers=true` is
refused, naming the gate, while either gate is off:

```shell
helm upgrade kubevela kubevela/vela-core -n vela-system --reuse-values \
  --set featureGates.enableApplicationScopedPolicies=true \
  --set featureGates.enableGlobalPolicies=true
vela addon enable cert-manager namespaceIssuers=true
```

| Annotation on the Namespace | Issuer |
| --- | --- |
| `cert-manager.oam.dev/cluster-issuer: <name>` | The ClusterIssuer `<name>` |
| `cert-manager.oam.dev/issuer: <name>` | The Issuer `<name>` in that namespace |

```shell
kubectl annotate namespace team-a cert-manager.oam.dev/cluster-issuer=letsencrypt-team-a
```

An Application's own `issuerRef` always wins. The policy reads the namespace once per reconcile, and only for
Applications that use the `cert-manager/v1alpha1/certificate` trait. A namespace with both annotations is refused, since neither can be the
intended one: its Applications report `namespace <name> sets both cert-manager.oam.dev/issuer and
cert-manager.oam.dev/cluster-issuer; keep one`.

Setting `namespaceIssuers=false` later removes the policy.

## Checks and migrations

The addon runs its checks and migrations only when they have something to do: on an upgrade from 2.x, and whenever you
attach [your own](#your-own-migrations). They run on every cluster the addon deploys to, before the chart (the
`migrate-pre` step) and after it (`migrate-post`), each a Job in `vela-system`. A fresh install and an upgrade within
3.x run no Job and pull no image. What ran is recorded in the `cert-manager-migrate` ConfigMap there, with the release
the chart upgrades, which stays after the upgrade from 2.x so later upgrades keep finding the release it took over.

| Kind | Runs | Does |
| --- | --- | --- |
| Check | always | Refuses an upgrade cert-manager doesn't support, before anything changes |
| Migration | with `migration.enabled=true` | Changes what an earlier version of the addon left, once |

| Name | Kind | What it does |
| --- | --- | --- |
| `release-managed-by-2x` | Check | Refuses while the 2.x addon's HelmRelease still manages the release and nothing takes it over |
| `takeover-2x` | Migration | Suspends the 2.x HelmRelease and records its release, so the chart upgrades it in place |

A refusal stops the upgrade at that step, and nothing has changed. `vela status addon-cert-manager -n vela-system` shows the
step waiting, and the Job's log says why:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-cert-manager,batch.kubernetes.io/job-name --tail=3 --prefix
```

The Job keeps retrying, so the upgrade carries on by itself once what it named is fixed, or once you set a `version` it
allows. To do one migration's part yourself instead, switch it off with `migration.<name>.enabled=false`.

The Jobs run `ghcr.io/kubevela/addon-migrate:latest`, as the `cert-manager-migrate` ServiceAccount, allowed only the
objects the checks and migrations read and write. `migration.image` takes a mirror's copy.

### Your own migrations

A check or migration of your own is a ConfigMap in `vela-system`, labelled for the addon and in the `v1` format, with
one key per entry:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: cert-manager-team-checks
  namespace: vela-system
  labels:
    addons.oam.dev/migrations-for: cert-manager
  annotations:
    addons.oam.dev/migrations-format: v1
data:
  change-window: |
    kind: guard
    description: Refuses an upgrade outside the change window
    template: |
      import "vela/builtin"
      parameter: {}
      if context.to != context.from {
        stop: builtin.#Fail & {$params: message: "upgrades wait for the change window"}
      }
```

Attach it with `migration.attach={cert-manager-team-checks}`. An entry's `kind` is `guard` (a check, which always runs) or
`migration`; `phase` is `pre` (the default) or `post`; `from` and `to` limit it to a move between versions, as
`{major, minor, patch}` CUE constraints such as `{major: 1, minor: ">=20"}`. Its `template` is a workflow step, which
sees `context.from`, `context.to`, `context.namespace`, `context.installWith` and `context.planned` (the entries that
will run); `builtin.#Fail` refuses. Checks run before migrations, the addon's before yours; `after: <name>` places a
migration after another, and `replaces: <name>` runs yours in place of one of the addon's. Yours run as the same
ServiceAccount: anything they touch beyond what the addon's do needs a Role of yours bound to it.

## Upgrading from 2.x

Version 2.x installed cert-manager `v1.9.1` through the fluxcd addon, as a Flux `HelmRelease` whose Helm release is
called `<namespace>-cert-manager`: `cert-manager-cert-manager`, unless you set its `namespace` parameter. 3.0.0 takes
that release over and upgrades it in place to `v1.21.3`, so the CRDs, and every Issuer, Certificate and Secret in them,
stay where they are throughout:

```shell
vela addon upgrade cert-manager migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Migrations** and choose **Upgrade**. Before the chart, on every cluster
2.x deployed to, `takeover-2x` suspends the 2.x `HelmRelease`, so Flux leaves the release alone when the upgrade removes
it, and records the release's name for the chart to upgrade. `vela addon upgrade` keeps the 2.x `namespace` and
`clusters` parameters, so it looks where 2.x installed. With `installWith=flux` or `argo`, which don't read the record,
name the release too: `releaseName=cert-manager-cert-manager`.

Without `migration.enabled=true`, or a `releaseName` of your own (below), the upgrade is refused before anything
changes, since the 2.x `HelmRelease` still manages the release and the chart would clash with it:

```
upgrading from cert-manager 2.x: its HelmRelease cert-manager/cert-manager still manages the release
cert-manager-cert-manager, and the chart would clash with it. Set migration.enabled=true for the addon to take it
over, or suspend the HelmRelease yourself and set releaseName=cert-manager-cert-manager
```

The `release-managed-by-2x` check runs as well, on each cluster, so an upgrade naming the release while its
`HelmRelease` still manages it waits at `migrate-pre` until you suspend it.

### Taking it over yourself

Suspend the `HelmRelease` on every cluster 2.x deployed to (run it with `--context` for each one), in the namespace 2.x
installed into, then upgrade naming the release:

```shell
NS=cert-manager   # the 2.x namespace parameter, if you set one
kubectl --context <context> -n $NS patch helmrelease cert-manager --type=merge -p '{"spec":{"suspend":true}}'
vela addon upgrade cert-manager releaseName=$NS-cert-manager
```

`vela addon upgrade` remembers `releaseName`, so you only pass it once.

:::warning
Do not skip the suspend. Without it, Flux uninstalls the release as soon as the upgrade removes its `HelmRelease`, and
cert-manager is down until KubeVela installs it again.
:::

### What changes

| 2.x | 3.0.0 |
| --- | --- |
| Needs the fluxcd addon | Needs nothing else. Disable fluxcd once nothing else uses it. |
| `dns01` made a `letsencrypt` ClusterIssuer, a Certificate and a token Secret | Those are left running, released from the addon: they are yours now. New issuers are the [`cert-manager/v1alpha1/issuer`](#issuer) component's, with credentials in a Secret you create. |
| `dns01.alidns` installed the alidns webhook | The webhook is left running, released from the addon. 3.0.0 does not install it. |
| `replicas` | Kept, and now sets the webhook and CA injector too. |
| `staging`, `installCRDs`, `upgradeCRD` | Accepted and ignored. CRDs are always installed and upgraded, and kept unless `keepCRDs=false`. |

The 2.x parameters stay in the addon's stored parameters, since `vela addon upgrade` cannot remove them. If you set `dns01`, its API token is among them, in the
`addon-secret-cert-manager` Secret in `vela-system`. 3.0.0 never reads it; remove it, keeping the other parameters, with
[jq](https://jqlang.org):

```shell
if params=$(kubectl -n vela-system get secret addon-secret-cert-manager -o json | jq -ce '.data // {} |
  if has("addonParameterDataKey") then .addonParameterDataKey | @base64d | fromjson else map_values(@base64d) end |
  del(.dns01)') && [ -n "$params" ]; then
  kubectl -n vela-system patch secret addon-secret-cert-manager --type=json \
    -p "[{\"op\":\"replace\",\"path\":\"/data\",\"value\":{\"addonParameterDataKey\":\"$(printf %s "$params" | base64 | tr -d '\n')\"}}]"
else
  echo "could not read the parameters in addon-secret-cert-manager: nothing changed" >&2
fi
```

It reads either form of the Secret: parameters as JSON under `addonParameterDataKey`, or one entry each, as an older
vela wrote them, and writes them back as the first. The patch runs only once they are read and rewritten, so a failed
read never empties them.

## Known limitations

- **VelaUX cannot add these definitions to an application yet.** It lists them by their installed names, such as
  `cert-manager-v1alpha1-issuer`, and writes that name as the type, which KubeVela refuses for a crate's definition.
  Write the Application in YAML, with the full `cert-manager/v1alpha1/issuer` type, until VelaUX knows crates.

## Uninstall

```shell
vela addon disable cert-manager
```

cert-manager's CRDs, and every Certificate, Issuer and Secret, stay unless `keepCRDs` was `false`. So does the
namespace the addon installed into, with `cert-manager-webhook-ca` in it, the CA the webhook makes for itself at
runtime. Delete the namespace once nothing else of yours is in it, on each cluster the addon ran on.
