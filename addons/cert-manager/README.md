# cert-manager

[cert-manager](https://cert-manager.io) issues and renews TLS certificates in Kubernetes, from Let's Encrypt and other
ACME servers, your own CA, or self-signed. This addon installs it with its Helm chart and gives application teams two
definitions to use it:

| Definition | Type | What it does |
| --- | --- | --- |
| `cert-manager/v1alpha1/issuer` | component | A ClusterIssuer or Issuer: ACME, self-signed, or a CA |
| `cert-manager/v1alpha1/certificate` | trait | A Certificate for a component, written to a Secret its gateway or ingress serves |
| `cert-manager-default-issuer` | global policy, opt-in (`namespaceIssuers=true`) | Lets a namespace choose the issuer its certificates use |

The component and trait are the `v1alpha1` API line of the `cert-manager` crate, so an Application names them in full,
as `type: cert-manager/v1alpha1/issuer`; a bare `issuer` is refused.

Needs KubeVela 1.12 or later. On 1.11, enable the previous version: `vela addon enable cert-manager --version 2.2.0`.

## Enable

```shell
vela addon enable cert-manager
```

This installs chart `v1.21.3` from `https://charts.jetstack.io` into `cert-manager`, on every cluster. It needs
Kubernetes 1.33 or later, as chart `v1.21.3` does. Pass `clusters` to choose, and the addon's parameters for the rest:

```shell
vela addon enable cert-manager clusters='{local,edge-1}' replicas=2 highAvailability=true
```

### Installing with Flux or Argo CD

The chart installs with KubeVela's built-in `helmchart` component by default. If your platform runs its charts through
Flux or Argo CD, have the addon hand cert-manager to them instead:

| `installWith` | The addon creates | Needs |
| --- | --- | --- |
| `vela` (default) | the Helm release, through `helmchart` | nothing else |
| `flux` | a HelmRepository and HelmRelease in `vela-system` | the fluxcd addon 4.0.0 or later (Flux 2.3 or later) |
| `argo` | an Argo CD Application in `argocd` | the argocd addon 1.0.0 or later (Argo CD 3.1 or later) |

Both are in the experimental registry for now (`vela addon registry add experimental --type helm
--endpoint=https://kubevela.github.io/catalog/experimental/`), and an older one already enabled is refused: upgrade it
first.

Changing `installWith` on a running addon reinstalls cert-manager (a few seconds down; CRDs and certificates kept). Argo CD back to `vela` doesn't go through, as Helm won't take over what Argo CD applied: disable and enable again, or move it by hand as the docs describe.

```shell
vela addon enable cert-manager installWith=flux
```

### Already running cert-manager?

| You installed it with | Enable with |
| --- | --- |
| `helm install cert-manager` into `cert-manager` | The defaults. The addon adopts the release in place. |
| Anything else: your own Flux or Argo app, OLM, your cloud provider | `chartInstall=false`: the definitions only, and the install stays yours. |

### Chart version

Each addon version pins the chart it was tested with. To take a patch release early, or install from a mirror:

```shell
vela addon enable cert-manager version=v1.21.4 chart.repoURL=https://charts.example.com/jetstack
```

`version` takes a range within one major too, such as `~v1.21.0`; it upgrades cert-manager whenever a newer chart in it
is published, so the default is exact.

An override is yours to test: the definitions are checked against the pinned version. Anything older than `v1.15.0`
is refused: the chart only gained the `crds.enabled` and `crds.keep` values the addon sets in that release.

## Use

A Let's Encrypt issuer, and an application asking it for a certificate:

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
---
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

The certificate lands in the Secret `shop-tls`.

### The default issuer

A `cert-manager/v1alpha1/certificate` trait without `issuerRef` uses the ClusterIssuer named `default`, so create the platform's default
issuer under that name (an `cert-manager/v1alpha1/issuer` component called `default`, with `scope: cluster`).

With `namespaceIssuers=true` and global policies enabled (`featureGates.enableApplicationScopedPolicies` and
`featureGates.enableGlobalPolicies` on vela-core), a namespace can choose another with the annotation
`cert-manager.oam.dev/cluster-issuer: <name>`, or `cert-manager.oam.dev/issuer: <name>` for an Issuer in that namespace.
The policy runs for every Application on the cluster, which is why it is opt-in. Enabling it is refused while either
gate is off. Turning it off later removes it.

## Upgrading from 2.x

3.0.0 takes over the release 2.x installed through Flux and upgrades it in place, keeping every certificate:

```shell
vela addon upgrade cert-manager migration.enabled=true
```

Before the chart, on every cluster 2.x deployed to, the `takeover-2x` migration suspends the 2.x HelmRelease, so Flux
leaves the release alone when the upgrade removes it, and records the release for the chart to upgrade. Without
`migration.enabled=true` the upgrade is refused before anything changes, saying why. To do it yourself instead, suspend
the HelmRelease on each cluster first, then upgrade with `releaseName=<namespace>-cert-manager`.

An upgrade to an older `version` is refused before anything changes; the rule is `upgrades:` in `metadata.cue`. The
checks and migrations run only on an upgrade from 2.x (`_migrate.from` in `template.cue`) or with migrations of your
own attached: a fresh install and an upgrade within 3.x run none. They are declared in `migrations/`, and
`hack/addon-migrate/sync.sh` generates them into `resources/migrate/`.

The 2.x parameters are accepted and ignored, and what `dns01` created (the `letsencrypt` ClusterIssuer, its Certificate
and token Secret, the alidns webhook) is left running as your own. The fluxcd addon is no longer needed.

See the [cert-manager addon docs](https://kubevela.io/addons/catalog/cert-manager/upgrading#upgrading-from-2x) for what
changes and how to remove the stored token.
